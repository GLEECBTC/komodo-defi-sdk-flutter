import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';

import '../fake_fiat_provider.dart';

/// When the clock of the book tests starts.
final start = DateTime.utc(2026, 12, 21, 15);

/// The checkout of the order [orderId] at [providerId].
FiatCheckout checkoutOf(String orderId, {String providerId = 'transak'}) =>
    FiatCheckout(
      providerId: providerId,
      providerName: 'Transak',
      orderId: orderId,
      url: Uri.parse('https://global.transak.com?apiKey=key&sessionId=s'),
      trackingRef: 'key_$orderId',
    );

/// What a feed sends once it is open.
const feedOpened = FiatOrderFeedOpened();

/// What a feed sends when the provider reports [status].
FiatOrderUpdate statusOf(FiatOrderStatus status) =>
    FiatOrderStatusReported(status);

/// [order] as a store gives it back: on a later run.
FiatOrder readBack(FiatOrder order) => FiatOrder.fromJson(order.toJson())!;

/// An order kept by an earlier run: opened [age] before [start], and
/// reported at [status] [newsAge] before [start], or when it opened.
FiatOrder keptOrder(
  String id, {
  required Duration age,
  FiatOrderStatus? status,
  Duration? newsAge,
  bool dismissed = false,
}) {
  final opened = FiatOrder.opened(checkoutOf(id), start.subtract(age));
  final reported = status == null
      ? opened
      : opened.reported(status, start.subtract(newsAge ?? age));
  return dismissed ? reported.dismiss() : reported;
}

/// A store a test can read, slow down or break.
class TestStore implements FiatOrderStore {
  /// The orders kept, by wallet key.
  final kept = <String, List<JsonMap>>{};

  /// Every wallet key read, in order.
  final reads = <String>[];

  /// While set, reads wait for it.
  Completer<void>? readGate;

  /// While set, writes wait for it.
  Completer<void>? writeGate;

  /// What reads throw, while set.
  Error? readError;

  /// What writes throw, while set.
  Error? writeError;

  /// Whether a write throws before it returns, as a synchronous store
  /// might, rather than failing its future.
  bool throwsAtOnce = false;

  @override
  Future<List<JsonMap>> read(String walletKey) async {
    reads.add(walletKey);
    await readGate?.future;
    if (readError case final error?) throw error;
    return List.of(kept[walletKey] ?? const <JsonMap>[]);
  }

  @override
  Future<void> write(String walletKey, List<JsonMap> orders) {
    if (writeError case final error? when throwsAtOnce) throw error;
    return _write(walletKey, orders);
  }

  Future<void> _write(String walletKey, List<JsonMap> orders) async {
    await writeGate?.future;
    if (writeError case final error?) throw error;
    kept[walletKey] = orders;
  }

  /// The orders kept for [walletKey].
  List<FiatOrder?> ordersOf(String walletKey) => [
    for (final json in kept[walletKey] ?? const <JsonMap>[])
      FiatOrder.fromJson(json),
  ];
}

/// Books over a fake Transak and a [TestStore], on a fake clock.
class BookHarness {
  /// The provider that follows the orders.
  final transak = FakeFiatProvider('transak');

  /// Where the orders are kept.
  final store = TestStore();

  /// A book whose clock follows [async].
  FiatOrderBook newBook(FakeAsync async, {Stream<String?>? walletKeys}) =>
      FiatOrderBook(
        providers: [transak],
        store: store,
        walletKeys: walletKeys,
        now: () => start.add(async.elapsed),
      );

  /// Sends [update] on the newest feed.
  void report(FakeAsync async, FiatOrderUpdate update) {
    transak.feeds.last.add(update);
    async.flushMicrotasks();
  }
}
