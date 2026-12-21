import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import '../fake_fiat_provider.dart';
import 'order_book_harness.dart';

/// How the book keeps each wallet's orders apart as wallets sign in and
/// out.
void main() {
  late BookHarness harness;
  late FakeFiatProvider transak;
  late TestStore store;

  setUp(() {
    harness = BookHarness();
    transak = harness.transak;
    store = harness.store;
  });

  final paying = keptOrder(
    'order-a',
    age: const Duration(minutes: 5),
    status: FiatOrderStatus.pendingPayment,
  );

  test("each wallet has its own orders: a wallet's orders are followed "
      'again when it signs in, and no longer once it leaves', () {
    fakeAsync((async) {
      store.kept['wallet-a'] = [paying.toJson()];
      final wallets = StreamController<String?>();
      final book = harness.newBook(async, walletKeys: wallets.stream);

      wallets.add('wallet-a');
      async.flushMicrotasks();
      expect(book.current, [readBack(paying)]);
      expect(transak.watched, [readBack(paying)]);

      wallets.add('wallet-b');
      async.flushMicrotasks();
      expect(book.current, isEmpty);
      expect(transak.feeds.single.hasListener, isFalse);

      book.open(checkoutOf('order-b'));
      async.flushMicrotasks();
      expect(store.ordersOf('wallet-b').single?.id, 'order-b');
      expect(store.ordersOf('wallet-a'), [readBack(paying)]);

      wallets.add(null);
      async.flushMicrotasks();
      expect(book.current, isEmpty);
      expect(transak.feeds.last.hasListener, isFalse);
    });
  });

  test('the same wallet reported again changes nothing', () {
    fakeAsync((async) {
      store.kept['wallet-a'] = [paying.toJson()];
      final wallets = StreamController<String?>()..add('wallet-a');
      final book = harness.newBook(async, walletKeys: wallets.stream);
      async.flushMicrotasks();

      wallets.add('wallet-a');
      async.flushMicrotasks();

      expect(store.reads, ['wallet-a']);
      expect(book.current, hasLength(1));
      expect(transak.feeds.single.hasListener, isTrue);
    });
  });

  test('keeps an order opened while the orders load with them', () {
    fakeAsync((async) {
      final kept = FiatOrder.opened(checkoutOf('order-1'), start);
      store
        ..kept['wallet-a'] = [kept.toJson()]
        ..readGate = Completer<void>();
      final wallets = StreamController<String?>()..add('wallet-a');
      final book = harness.newBook(async, walletKeys: wallets.stream);
      async.elapse(const Duration(seconds: 1));
      final opened = book.open(checkoutOf('order-2'));
      store.readGate!.complete();
      async.flushMicrotasks();

      expect(book.current.map((o) => o.id), ['order-2', 'order-1']);
      expect(store.ordersOf('wallet-a').map((o) => o?.id), [
        'order-2',
        'order-1',
      ]);
      expect(transak.watched, [opened, readBack(kept)]);
    });
  });

  test('drops orders that load after another wallet signed in', () {
    fakeAsync((async) {
      store
        ..kept['wallet-a'] = [paying.toJson()]
        ..readGate = Completer<void>();
      final wallets = StreamController<String?>()..add('wallet-a');
      final book = harness.newBook(async, walletKeys: wallets.stream);
      async.flushMicrotasks();

      wallets.add('wallet-b');
      async.flushMicrotasks();
      store.readGate!.complete();
      async.flushMicrotasks();

      expect(book.current, isEmpty);
      expect(transak.watched, isEmpty);
      book.open(checkoutOf('order-b'));
      async.flushMicrotasks();
      expect(store.ordersOf('wallet-b').single?.id, 'order-b');
      expect(store.ordersOf('wallet-a'), [readBack(paying)]);
    });
  });

  test("reads a wallet's orders only once the writes before are done", () {
    fakeAsync((async) {
      final wallets = StreamController<String?>()..add('wallet-a');
      final book = harness.newBook(async, walletKeys: wallets.stream);
      async.flushMicrotasks();
      store.writeGate = Completer<void>();
      book.open(checkoutOf('order-1'));
      async.flushMicrotasks();

      wallets
        ..add('wallet-b')
        ..add('wallet-a');
      async.flushMicrotasks();
      expect(store.reads, ['wallet-a']);

      store.writeGate!.complete();
      async.flushMicrotasks();

      expect(book.current.map((o) => o.id), ['order-1']);
      expect(transak.feeds.last.hasListener, isTrue);
    });
  });

  test('signed out, follows an order without keeping it', () {
    fakeAsync((async) {
      final wallets = StreamController<String?>()..add(null);
      final book = harness.newBook(async, walletKeys: wallets.stream);
      async.flushMicrotasks();

      book.open(checkoutOf('order-1'));
      async.flushMicrotasks();

      expect(book.current, hasLength(1));
      expect(transak.feeds.single.hasListener, isTrue);
      expect(store.kept, isEmpty);
    });
  });

  group('a wallet stream that', () {
    final ends = <String, void Function(StreamController<String?>)>{
      'fails': (wallets) => wallets.addError(StateError('auth gone')),
      'ends': (wallets) => unawaited(wallets.close()),
    };
    for (final MapEntry(key: label, value: end) in ends.entries) {
      test('$label signs the wallet out', () {
        fakeAsync((async) {
          store.kept['wallet-a'] = [paying.toJson()];
          final wallets = StreamController<String?>()..add('wallet-a');
          final book = harness.newBook(async, walletKeys: wallets.stream);
          async.flushMicrotasks();
          expect(book.current, hasLength(1));

          end(wallets);
          async.flushMicrotasks();
          expect(book.current, isEmpty);
          expect(transak.feeds.single.hasListener, isFalse);

          book.open(checkoutOf('order-x'));
          async.flushMicrotasks();
          expect(store.ordersOf('wallet-a'), [readBack(paying)]);
        });
      });
    }

    test('fails, then reports the same wallet, loads its orders again', () {
      fakeAsync((async) {
        store.kept['wallet-a'] = [paying.toJson()];
        final wallets = StreamController<String?>()..add('wallet-a');
        final book = harness.newBook(async, walletKeys: wallets.stream);
        async.flushMicrotasks();
        wallets.addError(StateError('auth gone'));
        async.flushMicrotasks();
        expect(book.current, isEmpty);

        wallets.add('wallet-a');
        async.flushMicrotasks();

        expect(book.current, [readBack(paying)]);
        expect(transak.feeds.last.hasListener, isTrue);
      });
    });
  });
}
