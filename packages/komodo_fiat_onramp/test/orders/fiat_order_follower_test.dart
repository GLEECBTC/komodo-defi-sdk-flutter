import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_fiat_onramp/src/orders/fiat_order_follower.dart';
import 'package:test/test.dart';

/// A follower over feeds the test drives, and what it reported.
class _Harness {
  _Harness({FiatRetryPolicy retry = const FiatRetryPolicy()}) {
    follower = FiatOrderFollower(
      open: () {
        final feed = StreamController<FiatOrderUpdate>();
        feeds.add(feed);
        return feed.stream;
      },
      onTracking: tracking.add,
      onStatus: statuses.add,
      retry: retry,
    );
  }

  late final FiatOrderFollower follower;
  final feeds = <StreamController<FiatOrderUpdate>>[];
  final tracking = <FiatOrderTracking>[];
  final statuses = <FiatOrderStatus>[];
}

void main() {
  group('FiatRetryPolicy', () {
    test('waits twice as long after each drop, up to the longest wait', () {
      const retry = FiatRetryPolicy(longest: Duration(seconds: 10));

      expect(
        [for (var i = 1; i <= 5; i++) retry.delayAfter(i).inSeconds],
        [
          2,
          4,
          8,
          10,
          10,
        ],
      );
    });
  });

  test('reports the feed live once it opens, then each status', () {
    fakeAsync((async) {
      final harness = _Harness()..follower.start();
      async.flushMicrotasks();

      harness.feeds.single
        ..add(const FiatOrderFeedOpened())
        ..add(const FiatOrderStatusReported(FiatOrderStatus.pendingPayment))
        ..add(const FiatOrderStatusReported(FiatOrderStatus.inProgress));
      async.flushMicrotasks();

      expect(harness.tracking, [FiatOrderTracking.live]);
      expect(harness.statuses, [
        FiatOrderStatus.pendingPayment,
        FiatOrderStatus.inProgress,
      ]);
    });
  });

  test('takes a status as a sign that the feed is live', () {
    fakeAsync((async) {
      final harness = _Harness()..follower.start();
      async.flushMicrotasks();

      harness.feeds.single.add(
        const FiatOrderStatusReported(FiatOrderStatus.inProgress),
      );
      async.flushMicrotasks();

      expect(harness.tracking, [FiatOrderTracking.live]);
    });
  });

  group('when the feed drops', () {
    final drops = <String, void Function(StreamController<FiatOrderUpdate>)>{
      'with an error': (feed) => feed.addError(StateError('lost')),
      'by ending': (feed) => unawaited(feed.close()),
    };
    for (final MapEntry(key: label, value: drop) in drops.entries) {
      test('$label, reports it interrupted and reopens it after the first '
          'wait', () {
        fakeAsync((async) {
          final harness = _Harness()..follower.start();
          async.flushMicrotasks();
          harness.feeds.single.add(const FiatOrderFeedOpened());
          async.flushMicrotasks();

          drop(harness.feeds.single);
          async.flushMicrotasks();
          expect(harness.tracking.last, FiatOrderTracking.interrupted);

          async.elapse(const Duration(milliseconds: 1999));
          expect(harness.feeds, hasLength(1));
          async.elapse(const Duration(milliseconds: 1));
          expect(harness.feeds, hasLength(2));

          harness.feeds.last.add(const FiatOrderFeedOpened());
          async.flushMicrotasks();
          expect(harness.tracking, [
            FiatOrderTracking.live,
            FiatOrderTracking.interrupted,
            FiatOrderTracking.live,
          ]);
        });
      });
    }

    test('waits longer after each drop in a row, and never gives up', () {
      fakeAsync((async) {
        final harness = _Harness()..follower.start();
        async.flushMicrotasks();

        for (var i = 0; i < 10; i++) {
          harness.feeds.last.addError(StateError('lost'));
          async.elapse(const Duration(minutes: 1));
        }

        expect(harness.feeds, hasLength(11));
        expect(harness.tracking, [FiatOrderTracking.interrupted]);
      });
    });

    test('waits the first wait again once a reopened feed is live', () {
      fakeAsync((async) {
        final harness = _Harness()..follower.start();
        async.flushMicrotasks();
        for (var i = 0; i < 3; i++) {
          harness.feeds.last.addError(StateError('lost'));
          async.elapse(const Duration(minutes: 1));
        }
        harness.feeds.last.add(const FiatOrderFeedOpened());
        async.flushMicrotasks();

        harness.feeds.last.addError(StateError('lost'));
        async.elapse(const Duration(seconds: 2));

        expect(harness.feeds, hasLength(5));
      });
    });

    test('reopens a feed that could not be opened', () {
      fakeAsync((async) {
        var attempts = 0;
        final follower = FiatOrderFollower(
          open: () {
            attempts++;
            throw StateError('no provider');
          },
          onTracking: (_) {},
          onStatus: (_) {},
        )..start();

        async.elapse(const Duration(seconds: 7));

        expect(attempts, 3);
        follower.stop();
      });
    });
  });

  test('stops for good when the provider refuses the feed', () {
    fakeAsync((async) {
      final harness = _Harness()..follower.start();
      async.flushMicrotasks();

      harness.feeds.single.addError(const FiatOrderFeedRefused('no'));
      async.elapse(const Duration(minutes: 5));

      expect(harness.tracking, [FiatOrderTracking.stopped]);
      expect(harness.feeds, hasLength(1));
    });
  });

  test('stop closes the feed, cancels any reopening and reports nothing '
      'more', () {
    fakeAsync((async) {
      final harness = _Harness()..follower.start();
      async.flushMicrotasks();
      harness.feeds.single.addError(StateError('lost'));
      async.flushMicrotasks();

      harness.follower.stop();
      async.elapse(const Duration(minutes: 5));

      expect(harness.feeds, hasLength(1));
      expect(harness.tracking, [FiatOrderTracking.interrupted]);
    });
  });

  test('stop closes an open feed', () {
    fakeAsync((async) {
      final harness = _Harness()..follower.start();
      async.flushMicrotasks();
      expect(harness.feeds.single.hasListener, isTrue);

      harness.follower.stop();
      async.flushMicrotasks();

      expect(harness.feeds.single.hasListener, isFalse);
    });
  });

  test('reports a status before the feed it shows open, and nothing once '
      'the status stopped it', () {
    fakeAsync((async) {
      final tracking = <FiatOrderTracking>[];
      final feed = StreamController<FiatOrderUpdate>();
      late final FiatOrderFollower follower;
      follower = FiatOrderFollower(
        open: () => feed.stream,
        onTracking: tracking.add,
        // As the book does once an order ends.
        onStatus: (_) => follower.stop(),
      )..start();
      async.flushMicrotasks();

      feed.add(const FiatOrderStatusReported(FiatOrderStatus.success));
      async.flushMicrotasks();

      expect(tracking, isEmpty);
      expect(feed.hasListener, isFalse);
    });
  });
}
