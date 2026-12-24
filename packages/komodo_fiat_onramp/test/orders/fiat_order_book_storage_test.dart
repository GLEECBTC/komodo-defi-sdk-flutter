import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import '../fake_fiat_provider.dart';
import 'order_book_harness.dart';

/// How the book reads its orders back on a later run, and what it does
/// when its store fails.
void main() {
  late BookHarness harness;
  late FakeFiatProvider transak;
  late TestStore store;

  setUp(() {
    harness = BookHarness();
    transak = harness.transak;
    store = harness.store;
  });

  group('orders kept by an earlier run', () {
    test('are read back as far as they are still worth keeping', () {
      fakeAsync((async) {
        final orders = [
          keptOrder('fresh', age: const Duration(minutes: 5)),
          // Nothing followed it while the app was closed.
          keptOrder('unconfirmed', age: const Duration(hours: 2)),
          keptOrder(
            'paying',
            age: const Duration(days: 1),
            status: FiatOrderStatus.pendingPayment,
          ),
          keptOrder(
            'paying, dismissed',
            age: const Duration(days: 1, hours: 1),
            status: FiatOrderStatus.pendingPayment,
            dismissed: true,
          ),
          keptOrder(
            'done',
            age: const Duration(days: 2),
            status: FiatOrderStatus.success,
          ),
          keptOrder(
            'unconfirmed, dismissed',
            age: const Duration(hours: 2),
            dismissed: true,
          ),
          keptOrder(
            'done, dismissed',
            age: const Duration(days: 2),
            status: FiatOrderStatus.success,
            dismissed: true,
          ),
          keptOrder(
            'old',
            age: const Duration(days: 9),
            status: FiatOrderStatus.success,
            newsAge: const Duration(days: 8),
          ),
        ];
        store.kept[''] = [for (final o in orders) o.toJson()];

        final book = harness.newBook(async);
        async.flushMicrotasks();

        expect(
          {for (final o in book.current) o.id: o.tracking},
          {
            'fresh': FiatOrderTracking.interrupted,
            'unconfirmed': FiatOrderTracking.stopped,
            'paying': FiatOrderTracking.interrupted,
            'paying, dismissed': FiatOrderTracking.interrupted,
            'done': FiatOrderTracking.stopped,
          },
        );
        expect(book.current.map((o) => o.id), [
          'fresh',
          'unconfirmed',
          'paying',
          'paying, dismissed',
          'done',
        ]);
        expect(
          store.ordersOf('').map((o) => o?.id),
          book.current.map((o) => o.id),
        );
        expect(transak.watched.map((o) => o.id), [
          'fresh',
          'paying',
          'paying, dismissed',
        ]);
      });
    });

    test('show as possibly out of date until the provider reports again', () {
      fakeAsync((async) {
        final paying = keptOrder(
          'paying',
          age: const Duration(minutes: 10),
          status: FiatOrderStatus.pendingPayment,
        );
        store.kept[''] = [paying.toJson()];
        final book = harness.newBook(async);
        async.flushMicrotasks();
        expect(book.current, [readBack(paying)]);
        expect(book.current.single.tracking, FiatOrderTracking.interrupted);

        harness.report(async, feedOpened);
        expect(book.current.single.tracking, FiatOrderTracking.resumed);

        harness.report(async, statusOf(FiatOrderStatus.inProgress));
        expect(book.current.single.tracking, FiatOrderTracking.live);
      });
    });

    test('show an open order with no news for three days as no longer '
        'followed', () {
      fakeAsync((async) {
        final quiet = keptOrder(
          'quiet',
          age: const Duration(days: 4),
          status: FiatOrderStatus.inProgress,
        );
        store.kept[''] = [quiet.toJson()];

        final book = harness.newBook(async);
        async.flushMicrotasks();

        expect(book.current, [
          readBack(quiet).followed(FiatOrderTracking.stopped),
        ]);
        expect(transak.watched, isEmpty);
      });
    });

    test('show an order whose provider is gone as no longer followed', () {
      fakeAsync((async) {
        final orphan = FiatOrder.opened(
          checkoutOf('orphan', providerId: 'retired'),
          start,
        );
        store.kept[''] = [orphan.toJson()];

        final book = harness.newBook(async);
        async.flushMicrotasks();

        expect(book.current.single.tracking, FiatOrderTracking.stopped);
      });
    });

    test('are skipped where they cannot be read', () {
      fakeAsync((async) {
        final good = FiatOrder.opened(checkoutOf('good'), start);
        store.kept[''] = [
          {'id': 'broken'},
          good.toJson(),
        ];

        final book = harness.newBook(async);
        async.flushMicrotasks();

        expect(book.current, [readBack(good)]);
      });
    });
  });

  test('keeps an ended order without the reference that follows it', () {
    fakeAsync((async) {
      final book = harness.newBook(async);
      async.flushMicrotasks();
      book.open(checkoutOf('order-1'));
      async.flushMicrotasks();
      expect(store.kept['']!.single['trackingRef'], 'key_order-1');

      harness.report(async, statusOf(FiatOrderStatus.success));

      expect(store.kept['']!.single.containsKey('trackingRef'), isFalse);
      expect(store.ordersOf('').single?.status, FiatOrderStatus.success);
    });
  });

  group('when the store fails', () {
    test('a read that fails starts the book empty, and the orders it could '
        'not read are never written over', () {
      fakeAsync((async) {
        final kept = keptOrder(
          'kept',
          age: const Duration(minutes: 5),
          status: FiatOrderStatus.pendingPayment,
        );
        store
          ..kept[''] = [kept.toJson()]
          ..readError = StateError('disk gone');

        final book = harness.newBook(async);
        async.flushMicrotasks();
        book.open(checkoutOf('order-1'));
        async.flushMicrotasks();
        harness.report(async, statusOf(FiatOrderStatus.inProgress));

        expect(book.current.single.id, 'order-1');
        expect(transak.feeds.single.hasListener, isTrue);
        expect(store.ordersOf(''), [readBack(kept)]);
      });
    });

    for (final atOnce in [false, true]) {
      final how = atOnce ? 'at once' : 'later';
      test('a write that fails $how changes nothing the listeners see, and '
          'later writes are kept', () {
        fakeAsync((async) {
          store
            ..writeError = StateError('disk full')
            ..throwsAtOnce = atOnce;
          final book = harness.newBook(async);
          async.flushMicrotasks();
          book.open(checkoutOf('order-1'));
          async.flushMicrotasks();
          expect(store.kept, isEmpty);

          store.writeError = null;
          harness.report(async, statusOf(FiatOrderStatus.inProgress));

          expect(book.current.single.status, FiatOrderStatus.inProgress);
          expect(store.ordersOf('').single?.status, FiatOrderStatus.inProgress);
          var disposed = false;
          unawaited(book.dispose().then((_) => disposed = true));
          async.flushMicrotasks();
          expect(disposed, isTrue);
        });
      });
    }
  });
}
