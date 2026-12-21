import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import '../fake_fiat_provider.dart';
import 'order_book_harness.dart';

/// How the book records, follows, hides and drops orders. Reading and
/// keeping them is in `fiat_order_book_storage_test.dart`, and changing
/// wallets in `fiat_order_book_wallet_test.dart`.
void main() {
  late BookHarness harness;
  late FakeFiatProvider transak;
  late TestStore store;

  setUp(() {
    harness = BookHarness();
    transak = harness.transak;
    store = harness.store;
  });

  group('an order opened at a checkout', () {
    test('is recorded, kept and followed through its provider', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();

        final order = book.open(checkoutOf('order-1'));
        async.flushMicrotasks();

        expect(book.current, [order]);
        expect(order, FiatOrder.opened(checkoutOf('order-1'), start));
        expect(transak.watched, [order]);
        expect(store.ordersOf(''), [readBack(order)]);
      });
    });

    test('is recorded once', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();

        final first = book.open(checkoutOf('order-1'));
        final again = book.open(checkoutOf('order-1'));

        expect(again, same(first));
        expect(book.current, hasLength(1));
        expect(transak.feeds, hasLength(1));
      });
    });

    test('comes first among the orders', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();

        book.open(checkoutOf('order-1'));
        async.elapse(const Duration(minutes: 1));
        book.open(checkoutOf('order-2'));

        expect(book.current.map((o) => o.id), ['order-2', 'order-1']);
      });
    });
  });

  test('shows listeners the orders now and after each change', () {
    fakeAsync((async) {
      final book = harness.newBook(async);
      async.flushMicrotasks();
      final seen = <List<String>>[];
      book.watch().listen(
        (orders) => seen.add([
          for (final o in orders) '${o.status?.name} ${o.tracking.name}',
        ]),
      );
      async.flushMicrotasks();

      book.open(checkoutOf('order-1'));
      async.flushMicrotasks();
      harness
        ..report(async, feedOpened)
        ..report(async, statusOf(FiatOrderStatus.inProgress))
        ..report(async, statusOf(FiatOrderStatus.success));

      expect(seen, [
        <String>[],
        ['null connecting'],
        ['null live'],
        ['inProgress live'],
        ['success stopped'],
      ]);
      expect(transak.feeds.single.hasListener, isFalse);
      expect(store.ordersOf('').single?.status, FiatOrderStatus.success);
    });
  });

  group('when the feed drops', () {
    test('the order shows as interrupted, then as possibly out of date '
        'once the feed is back, until the provider reports again', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, statusOf(FiatOrderStatus.pendingPayment));

        transak.feeds.last.addError(StateError('lost'));
        async.flushMicrotasks();
        expect(book.current.single.tracking, FiatOrderTracking.interrupted);

        async.elapse(const Duration(seconds: 2));
        harness.report(async, feedOpened);
        expect(transak.feeds, hasLength(2));
        // A change the provider sent meanwhile is lost.
        expect(book.current.single.tracking, FiatOrderTracking.resumed);

        harness.report(async, statusOf(FiatOrderStatus.inProgress));
        expect(book.current.single.tracking, FiatOrderTracking.live);
      });
    });

    test('a status that comes as the feed reopens brings the order up to '
        'date at once', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        transak.feeds.last.addError(StateError('lost'));
        async.elapse(const Duration(seconds: 2));
        final seen = <String>[];
        book.watch().listen(
          (orders) => seen.add(
            '${orders.single.status?.name} ${orders.single.tracking.name}',
          ),
        );
        async.flushMicrotasks();

        harness.report(async, statusOf(FiatOrderStatus.inProgress));

        expect(seen, ['null interrupted', 'inProgress live']);
      });
    });
  });

  test('shows the order stopped when the provider refuses its feed', () {
    fakeAsync((async) {
      final book = harness.newBook(async);
      async.flushMicrotasks();
      book.open(checkoutOf('order-1'));
      async.flushMicrotasks();

      transak.feeds.last.addError(const FiatOrderFeedRefused('no'));
      async.elapse(const Duration(minutes: 5));

      expect(book.current.single.tracking, FiatOrderTracking.stopped);
      expect(book.current.single.isOpen, isTrue);
      expect(transak.feeds, hasLength(1));
    });
  });

  group('how long an order is followed', () {
    test('an order the provider never reports on, heard all along, is '
        'dropped an hour after it opened: the buyer left the checkout', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, feedOpened);

        async.elapse(const Duration(minutes: 59));
        expect(book.current, hasLength(1));
        async.elapse(const Duration(minutes: 1));

        expect(book.current, isEmpty);
        expect(store.ordersOf(''), isEmpty);
        expect(transak.feeds.single.hasListener, isFalse);
      });
    });

    test('an order with no status whose feed dropped in that hour is kept, '
        'no longer followed: the buyer may have paid meanwhile', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, feedOpened);
        transak.feeds.last.addError(StateError('lost'));
        async.elapse(const Duration(seconds: 2));
        harness.report(async, feedOpened);

        async.elapse(const Duration(hours: 1));

        expect(book.current.single.status, isNull);
        expect(book.current.single.tracking, FiatOrderTracking.stopped);
        expect(store.ordersOf('').single?.id, 'order-1');
        expect(transak.feeds.last.hasListener, isFalse);
      });
    });

    test('an order with no news for three days is no longer followed, and '
        'shows it', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, statusOf(FiatOrderStatus.pendingPayment));

        async.elapse(const Duration(days: 2));
        harness.report(async, statusOf(FiatOrderStatus.inProgress));
        async.elapse(const Duration(days: 3) - const Duration(seconds: 1));
        expect(book.current.single.tracking, FiatOrderTracking.live);
        async.elapse(const Duration(seconds: 1));

        expect(book.current.single.tracking, FiatOrderTracking.stopped);
        expect(book.current.single.status, FiatOrderStatus.inProgress);
        expect(transak.feeds.single.hasListener, isFalse);
      });
    });

    test('a dismissed order is dropped once it is no longer followed', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, statusOf(FiatOrderStatus.pendingPayment));
        unawaited(book.dismiss('order-1'));

        async.elapse(const Duration(days: 3));

        expect(book.current, isEmpty);
        expect(store.ordersOf(''), isEmpty);
        expect(transak.feeds.single.hasListener, isFalse);
      });
    });
  });

  group('dismissing', () {
    test('an open order hides it while it is followed, and forgets it once '
        'it ends', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();

        unawaited(book.dismiss('order-1'));
        async.flushMicrotasks();
        expect(book.current.single.dismissed, isTrue);
        expect(store.ordersOf('').single?.dismissed, isTrue);
        expect(transak.feeds.single.hasListener, isTrue);

        harness.report(async, statusOf(FiatOrderStatus.success));
        expect(book.current, isEmpty);
        expect(store.ordersOf(''), isEmpty);
      });
    });

    test('an ended order forgets it', () {
      fakeAsync((async) {
        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, statusOf(FiatOrderStatus.failed));

        unawaited(book.dismiss('order-1'));
        async.flushMicrotasks();

        expect(book.current, isEmpty);
        expect(store.ordersOf(''), isEmpty);
      });
    });
  });

  test('forgetting an order stops following it and drops it from the '
      'store', () {
    fakeAsync((async) {
      final book = harness.newBook(async);
      async.flushMicrotasks();
      book
        ..open(checkoutOf('order-1'))
        ..open(checkoutOf('order-2'));
      async.flushMicrotasks();

      unawaited(book.forget('order-1'));
      async.flushMicrotasks();

      expect(book.current.map((o) => o.id), ['order-2']);
      expect(store.ordersOf('').map((o) => o?.id), ['order-2']);
      expect(transak.feeds.first.hasListener, isFalse);
      expect(transak.feeds.last.hasListener, isTrue);
    });
  });

  test('dispose closes the feeds and ends the orders stream', () {
    fakeAsync((async) {
      final book = harness.newBook(async);
      async.flushMicrotasks();
      book.open(checkoutOf('order-1'));
      var ended = false;
      book.watch().listen(null, onDone: () => ended = true);
      async.flushMicrotasks();

      unawaited(book.dispose());
      async.flushMicrotasks();

      expect(transak.feeds.single.hasListener, isFalse);
      expect(ended, isTrue);
      expect(async.pendingTimers, isEmpty);
    });
  });
}
