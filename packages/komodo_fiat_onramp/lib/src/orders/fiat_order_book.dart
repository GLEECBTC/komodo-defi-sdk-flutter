import 'dart:async';

import 'package:komodo_fiat_onramp/src/host/fiat_onramp_host.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_order.dart';
import 'package:komodo_fiat_onramp/src/orders/fiat_order_archive.dart';
import 'package:komodo_fiat_onramp/src/orders/fiat_order_follower.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_onramp_provider.dart';
import 'package:logging/logging.dart';

/// The orders placed in the signed-in wallet, each followed through its
/// provider's feed until it ends.
///
/// One book serves the app for as long as it runs, whatever page is open.
/// It keeps each wallet's orders in a [FiatOrderStore], so that after a
/// restart it follows them again. When the wallet changes, it stops
/// following the last wallet's orders and loads the new wallet's.
///
/// Listeners of [watch] see every change: a new order, a status, a dropped
/// or reopened feed, a dismissal.
final class FiatOrderBook {
  /// Creates a book that follows orders through [providers] and keeps them
  /// in [store], in memory by default.
  ///
  /// [walletKeys] reports the key of each wallet that signs in, and null
  /// when none is signed in. A wallet's key must not change, across runs
  /// either: its orders are kept under it. If [walletKeys] fails or ends,
  /// the book takes it that no wallet is signed in. Without [walletKeys],
  /// the book keeps one list for all.
  ///
  /// An order is followed until it ends or goes [followFor] without news,
  /// and forgotten [keepFor] after its last news. One the provider never
  /// reports on is followed for [abandonAfter]: if the app heard its feed
  /// all that time, the buyer left the checkout and the order is dropped.
  FiatOrderBook({
    required List<FiatOnrampProvider> providers,
    FiatOrderStore? store,
    Stream<String?>? walletKeys,
    this.retry = const FiatRetryPolicy(),
    this.abandonAfter = const Duration(hours: 1),
    this.followFor = const Duration(days: 3),
    this.keepFor = const Duration(days: 7),
    DateTime Function()? now,
  }) : _providers = {for (final provider in providers) provider.id: provider},
       _archive = FiatOrderArchive(store ?? InMemoryFiatOrderStore()),
       _now = now ?? DateTime.now {
    if (walletKeys == null) {
      unawaited(_switchTo(_anyWallet));
    } else {
      _walletKeys = walletKeys.listen(
        _onWallet,
        onError: (Object error) {
          _log.warning('The signed-in wallet is unknown', error);
          _onWallet(null);
        },
        onDone: () => _onWallet(null),
      );
    }
  }

  /// The waits between reopenings of a dropped feed.
  final FiatRetryPolicy retry;

  /// How long an order the provider never reports on is kept.
  final Duration abandonAfter;

  /// How long an order is followed without news.
  final Duration followFor;

  /// How long an order is kept after its last news.
  final Duration keepFor;

  static const _anyWallet = '';
  static final _log = Logger('FiatOrderBook');

  final Map<String, FiatOnrampProvider> _providers;
  final FiatOrderArchive _archive;
  final DateTime Function() _now;
  final _changes = StreamController<List<FiatOrder>>.broadcast();
  final _followers = <String, FiatOrderFollower>{};
  StreamSubscription<String?>? _walletKeys;
  List<FiatOrder> _orders = const [];
  String? _wallet;
  var _walletKnown = false;
  var _generation = 0;
  var _disposed = false;
  Timer? _sweep;

  /// The signed-in wallet's orders, newest first.
  List<FiatOrder> get current => _orders;

  /// [current] now and after each change, newest first.
  Stream<List<FiatOrder>> watch() => Stream.multi((listener) {
    listener.add(_orders);
    final changes = _changes.stream.listen(
      listener.add,
      onDone: listener.close,
    );
    // A broadcast subscription lets go at once, so there is nothing to wait
    // for. Returning its cancel future would delay the end of this stream
    // to a microtask in the root zone, which fake time never runs.
    listener.onCancel = () => unawaited(changes.cancel());
  });

  /// The order [id], if the book has it.
  FiatOrder? order(String id) {
    for (final order in _orders) {
      if (order.id == id) return order;
    }
    return null;
  }

  /// Records the order whose checkout is [checkout] and follows it.
  FiatOrder open(FiatCheckout checkout) {
    final known = order(checkout.orderId);
    if (known != null) return known;
    final opened = FiatOrder.opened(checkout, _now());
    if (_disposed) return opened;
    _log.info('Following $opened');
    _set([opened, ..._orders]);
    _save();
    _follow(opened);
    _armSweep();
    return opened;
  }

  /// Hides the order [id]: the buyer has moved on from it. An open order is
  /// still followed until it ends; an ended one is forgotten.
  Future<void> dismiss(String id) {
    final order = this.order(id);
    if (order == null || order.dismissed) return _archive.settled;
    if (order.isOpen) {
      _replace(order.dismiss());
    } else {
      _set([..._orders]..remove(order));
    }
    _save();
    return _archive.settled;
  }

  /// Forgets the order [id] and stops following it: its checkout never
  /// reached the buyer.
  Future<void> forget(String id) {
    final order = this.order(id);
    if (order == null) return _archive.settled;
    _followers.remove(id)?.stop();
    _set([..._orders]..remove(order));
    _save();
    _armSweep();
    return _archive.settled;
  }

  /// Stops following orders. The book is not used after this.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    // The host's stream may take time to let go; the book does not wait.
    unawaited(_walletKeys?.cancel());
    _stopFollowing();
    _archive.close();
    await _archive.settled;
    await _changes.close();
  }

  void _onWallet(String? walletKey) {
    // After an error, the same wallet signing in is news again.
    if (_walletKnown && walletKey == _wallet) return;
    _walletKnown = true;
    _wallet = walletKey;
    unawaited(_switchTo(walletKey));
  }

  Future<void> _switchTo(String? walletKey) async {
    if (_disposed) return;
    final generation = ++_generation;
    _stopFollowing();
    _set(const []);
    if (walletKey == null) {
      _archive.close();
      return;
    }
    final kept = await _archive.read(walletKey);
    if (generation != _generation) return;
    final now = _now();
    final loaded = [
      for (final order in kept)
        if (_keeps(order, now)) order,
    ];
    // An order opened while the wallet's orders loaded is newer than them.
    final opened = {for (final order in _orders) order.id};
    _set([
      ..._orders,
      for (final order in loaded)
        if (!opened.contains(order.id)) order,
    ]);
    if (opened.isNotEmpty || loaded.length != kept.length) _save();
    loaded.forEach(_follow);
    _armSweep();
  }

  /// Whether [order], read back at [now], is still worth keeping: it is
  /// shown, or it is dismissed but still followed. Nothing followed an order
  /// read back while it was away, so one with no status is kept too: the
  /// buyer may have paid in the meantime.
  bool _keeps(FiatOrder order, DateTime now) =>
      now.isBefore(order.updatedAt.add(keepFor)) &&
      (!order.dismissed ||
          (order.isOpen && now.isBefore(_followedUntil(order))));

  DateTime _abandonedAt(FiatOrder order) => order.createdAt.add(abandonAfter);

  /// When following [order] stops, unless news arrives first.
  DateTime _followedUntil(FiatOrder order) => order.status == null
      ? _abandonedAt(order)
      : order.updatedAt.add(followFor);

  void _follow(FiatOrder order) {
    if (!order.isOpen || _followers.containsKey(order.id)) return;
    final provider = _providers[order.providerId];
    if (provider == null || !_now().isBefore(_followedUntil(order))) {
      _replace(order.followed(FiatOrderTracking.stopped));
      return;
    }
    _followers[order.id] = FiatOrderFollower(
      open: () => provider.watchOrder(order),
      onTracking: (tracking) => _onTracking(order.id, tracking),
      onStatus: (status) => _onStatus(order.id, status),
      retry: retry,
      label: order.toString(),
    )..start();
  }

  void _onTracking(String id, FiatOrderTracking tracking) {
    final order = this.order(id);
    if (order != null) _replace(order.followed(tracking));
  }

  void _onStatus(String id, FiatOrderStatus status) {
    final order = this.order(id);
    if (order == null) return;
    final reported = order.reported(status, _now());
    // An ended order takes no more reports.
    if (identical(reported, order)) return;
    if (reported.status != order.status) _log.info('$reported');
    if (reported.isOpen) {
      _replace(reported);
    } else {
      _followers.remove(id)?.stop();
      // A dismissed order is kept only until it ends.
      if (reported.dismissed) {
        _set([..._orders]..remove(order));
      } else {
        _replace(reported);
      }
    }
    _save();
    _armSweep();
  }

  /// Stops following orders that went too long without news, and drops
  /// those nobody needs: dismissed ones, and those the buyer abandoned.
  void _sweepOrders() {
    final now = _now();
    var removed = false;
    for (final id in [..._followers.keys]) {
      final order = this.order(id);
      if (order == null || now.isBefore(_followedUntil(order))) continue;
      _followers.remove(id)?.stop();
      // A provider reports an order once the buyer places it. With its feed
      // heard all along and no status, the buyer left the checkout.
      final abandoned =
          order.status == null && order.tracking == FiatOrderTracking.live;
      if (order.dismissed || abandoned) {
        _log.info('Dropping $order: ${abandoned ? 'abandoned' : 'dismissed'}');
        _set([..._orders]..remove(order));
        removed = true;
      } else {
        _log.info('No longer following $order: no news for too long');
        _replace(order.followed(FiatOrderTracking.stopped));
      }
    }
    if (removed) _save();
    _armSweep();
  }

  void _armSweep() {
    _sweep?.cancel();
    DateTime? next;
    for (final id in _followers.keys) {
      final order = this.order(id);
      if (order == null) continue;
      final until = _followedUntil(order);
      if (next == null || until.isBefore(next)) next = until;
    }
    if (next == null || _disposed) return;
    final wait = next.difference(_now());
    _sweep = Timer(wait.isNegative ? Duration.zero : wait, _sweepOrders);
  }

  void _stopFollowing() {
    _sweep?.cancel();
    for (final follower in _followers.values) {
      follower.stop();
    }
    _followers.clear();
  }

  void _replace(FiatOrder order) {
    final index = _orders.indexWhere((o) => o.id == order.id);
    if (index < 0 || _orders[index] == order) return;
    _set([..._orders]..[index] = order);
  }

  void _set(List<FiatOrder> orders) {
    _orders = List.unmodifiable(orders);
    if (!_changes.isClosed) _changes.add(_orders);
  }

  /// Keeps the wallet's orders. They stay in memory only while no wallet's
  /// orders are read: signed out, while they are read, or if they can't be.
  void _save() => _archive.write(_orders);
}
