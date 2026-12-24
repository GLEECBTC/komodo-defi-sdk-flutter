import 'dart:async';

import 'package:komodo_fiat_onramp/src/models/fiat_order.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_order_feed.dart';
import 'package:logging/logging.dart';

/// How long to wait before reopening an order's feed after it drops.
final class FiatRetryPolicy {
  /// Waits [first] after the first drop, twice as long after each further
  /// drop in a row, and never longer than [longest].
  const FiatRetryPolicy({
    this.first = const Duration(seconds: 2),
    this.longest = const Duration(minutes: 1),
  });

  /// The wait after the first drop.
  final Duration first;

  /// The longest wait.
  final Duration longest;

  /// The wait after [failures] drops in a row, counting from one.
  Duration delayAfter(int failures) {
    var delay = first;
    for (var i = 1; i < failures && delay < longest; i++) {
      delay *= 2;
    }
    return delay < longest ? delay : longest;
  }
}

/// Follows one order's feed: it reports how the feed is followed and each
/// status the provider sends, and reopens the feed whenever it drops, for as
/// long as it runs.
///
/// It stops when [stop] is called or when the provider refuses the feed
/// ([FiatOrderFeedRefused]). Deciding when an order needs no more following
/// is the caller's.
final class FiatOrderFollower {
  /// Creates a follower that opens the feed with `open` and reports to
  /// `onTracking` and `onStatus`. Its log lines name the order by `label`.
  FiatOrderFollower({
    required this._open,
    required this._onTracking,
    required this._onStatus,
    this.retry = const FiatRetryPolicy(),
    this._label = 'order',
  });

  /// The waits between reopenings.
  final FiatRetryPolicy retry;

  final Stream<FiatOrderUpdate> Function() _open;
  final void Function(FiatOrderTracking tracking) _onTracking;
  final void Function(FiatOrderStatus status) _onStatus;
  final String _label;

  StreamSubscription<FiatOrderUpdate>? _feed;
  Timer? _reopen;
  FiatOrderTracking _tracking = FiatOrderTracking.connecting;
  var _failures = 0;
  var _started = false;
  var _stopped = false;

  static final _log = Logger('FiatOrderFollower');

  /// Opens the feed. Calls after the first do nothing.
  void start() {
    if (_started || _stopped) return;
    _started = true;
    _listen();
  }

  /// Closes the feed for good. Nothing is reported after this.
  void stop() {
    _stopped = true;
    _reopen?.cancel();
    unawaited(_feed?.cancel());
    _feed = null;
  }

  void _listen() {
    if (_stopped) return;
    final Stream<FiatOrderUpdate> feed;
    try {
      feed = _open();
    } on Object catch (error) {
      _dropped(error);
      return;
    }
    _feed = feed.listen(
      _onUpdate,
      onError: _onError,
      onDone: () => _dropped(null),
      cancelOnError: true,
    );
  }

  void _onUpdate(FiatOrderUpdate update) {
    if (_stopped) return;
    _failures = 0;
    if (update case FiatOrderStatusReported(:final status)) _onStatus(status);
    // Either kind of update shows the feed open.
    _track(FiatOrderTracking.live);
  }

  void _onError(Object error, StackTrace stackTrace) {
    if (_stopped) return;
    if (error is FiatOrderFeedRefused) {
      _log.warning('The $_label feed was refused: ${error.reason}');
      stop();
      _onTracking(_tracking = FiatOrderTracking.stopped);
      return;
    }
    _dropped(error);
  }

  void _dropped(Object? error) {
    if (_stopped) return;
    _feed = null;
    final delay = retry.delayAfter(++_failures);
    _log.info(
      'The $_label feed dropped'
      '${error == null ? '' : ' (${error.runtimeType})'}; '
      'reopening in ${delay.inSeconds} s',
    );
    _track(FiatOrderTracking.interrupted);
    _reopen = Timer(delay, _listen);
  }

  void _track(FiatOrderTracking tracking) {
    if (_stopped || tracking == _tracking) return;
    _tracking = tracking;
    _onTracking(tracking);
  }
}
