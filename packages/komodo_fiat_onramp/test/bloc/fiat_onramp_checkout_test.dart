import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../fixtures.dart';
import 'onramp_mocks.dart';

const _wait = Duration(milliseconds: 20);
const _refusal = FiatProviderRejected(
  providerId: 'transak',
  message: 'Invalid wallet address',
  statusCode: 400,
);

void main() {
  late OnrampMocks mocks;

  setUpAll(registerFallbacks);
  setUp(() => mocks = OnrampMocks());

  group('canSubmit', () {
    test('is true for a real quote of the amount on screen, with an address, '
        'signed in', () {
      expect(readyState().canSubmit, isTrue);
    });

    test('is true for the amount quoted, however it is typed', () {
      for (final text in ['100.00', '100,0', ' 100 ']) {
        final state = readyState().copyWith(amountText: text);
        expect(state.canSubmit, isTrue, reason: text);
      }
    });

    final cannot = <String, FiatOnrampState Function()>{
      'for an estimate': () => readyState().copyWith(
        selectedOffer: () => offersOf('100', estimate: true).first,
      ),
      'with the amount below the method minimum': () {
        final offers = offersOf('10');
        return readyState(amountText: '10').copyWith(
          offers: offers,
          selectedOffer: () => offers.last,
        );
      },
      'with an amount that is not one': () =>
          readyState().copyWith(amountText: '1e3'),
      'without an address': () => readyState().copyWith(address: () => null),
      'signed out': () => readyState().copyWith(signedIn: false),
      'without an offer': () =>
          readyState().copyWith(selectedOffer: () => null),
      'while pricing': () => readyState().copyWith(
        offersStatus: FiatOnrampLoadStatus.loading,
      ),
      'while submitting': () => readyState().copyWith(submitting: true),
      'when the amount typed is not the amount quoted': () =>
          readyState().copyWith(amountText: '150'),
      'when the quote is in another currency': () =>
          readyState().copyWith(fiat: () => usd),
      'when the quote is for another asset': () =>
          readyState().copyWith(asset: () => eth),
    };
    for (final MapEntry(key: label, value: state) in cannot.entries) {
      test('is false $label', () => expect(state().canSubmit, isFalse));
    }

    for (final withEstimate in [false, true]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'is false after typing, until the offers for the new amount arrive '
        '(${withEstimate ? 'with' : 'without'} an estimate)',
        setUp: () => when(
          mocks.estimate,
        ).thenReturn(withEstimate ? offersOf('150', estimate: true) : null),
        build: () => mocks.bloc(),
        seed: readyState,
        act: (bloc) => bloc.add(const FiatOnrampAmountChanged('150')),
        wait: _wait,
        expect: () => [
          isA<FiatOnrampState>()
              .having((state) => state.amountText, 'amountText', '150')
              .having(
                (state) => state.selectedOffer,
                'selectedOffer',
                isNotNull,
              )
              .having((state) => state.canSubmit, 'canSubmit', isFalse),
          isA<FiatOnrampState>()
              .having((state) => state.isPricing, 'isPricing', isTrue)
              .having((state) => state.canSubmit, 'canSubmit', isFalse),
          isA<FiatOnrampState>()
              .having((state) => state.offers, 'offers', offersOf('150'))
              .having((state) => state.canSubmit, 'canSubmit', isTrue),
        ],
      );
    }
  });

  group('submitting', () {
    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'opens a checkout for the selected offer and address, then follows '
      'the order',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) async {
        bloc.add(const FiatOnrampSubmitted());
        await pumpEventQueue();
        mocks.statuses
          ..add(FiatOrderStatus.pendingPayment)
          ..add(FiatOrderStatus.inProgress)
          ..add(FiatOrderStatus.success);
      },
      wait: _wait,
      expect: () => [
        readyState().copyWith(submitting: true),
        readyState().copyWith(checkout: () => checkout),
        for (final status in [
          FiatOrderStatus.pendingPayment,
          FiatOrderStatus.inProgress,
          FiatOrderStatus.success,
        ])
          readyState().copyWith(
            checkout: () => checkout,
            orderStatus: () => status,
          ),
      ],
      verify: (_) {
        verify(
          () => mocks.repository.createCheckout(
            offer: readyState().selectedOffer!,
            address: 'BTC-receive-1',
          ),
        ).called(1);
        verify(() => mocks.repository.watchOrder(checkout)).called(1);
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'pays with the address and offer the buyer chose',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc
        ..add(FiatOnrampAddressSelected(addressesOf(btc).keys.last))
        ..add(FiatOnrampOfferSelected(readyState().offers.last))
        ..add(const FiatOnrampSubmitted()),
      wait: _wait,
      verify: (_) => verify(
        () => mocks.repository.createCheckout(
          offer: readyState().offers.last,
          address: 'BTC-receive-2',
        ),
      ).called(1),
    );

    late Completer<FiatCheckout> opening;
    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'twice while the first checkout opens opens one checkout',
      setUp: () {
        opening = Completer<FiatCheckout>();
        when(mocks.createCheckout).thenAnswer((_) => opening.future);
      },
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) async {
        bloc.add(const FiatOnrampSubmitted());
        await pumpEventQueue();
        bloc.add(const FiatOnrampSubmitted());
        await pumpEventQueue();
        opening.complete(checkout);
      },
      wait: _wait,
      verify: (bloc) {
        verify(mocks.createCheckout).called(1);
        expect(bloc.state.checkout, checkout);
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'does nothing when the buyer cannot submit',
      build: () => mocks.bloc(),
      seed: () => readyState().copyWith(amountText: '150'),
      act: (bloc) => bloc.add(const FiatOnrampSubmitted()),
      wait: _wait,
      expect: () => const <FiatOnrampState>[],
      verify: (_) => verifyNever(mocks.createCheckout),
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'reports a checkout that fails and follows nothing',
      setUp: () => when(mocks.createCheckout).thenThrow(_refusal),
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampSubmitted()),
      wait: _wait,
      expect: () => [
        readyState().copyWith(submitting: true),
        readyState().copyWith(checkoutFailure: () => _refusal),
      ],
      verify: (_) => verifyNever(() => mocks.repository.watchOrder(any())),
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'ignores a status for a checkout the buyer dismissed',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) async {
        bloc.add(const FiatOnrampSubmitted());
        await pumpEventQueue();
        bloc.add(const FiatOnrampOrderDismissed());
        await pumpEventQueue();
        mocks.statuses.add(FiatOrderStatus.success);
      },
      wait: _wait,
      expect: () => [
        readyState().copyWith(submitting: true),
        readyState().copyWith(checkout: () => checkout),
        readyState(),
      ],
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'keeps following the order after the order channel errs',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) async {
        bloc.add(const FiatOnrampSubmitted());
        await pumpEventQueue();
        mocks.statuses
          ..addError(StateError('channel lost'))
          ..add(FiatOrderStatus.success);
      },
      wait: _wait,
      errors: () => isEmpty,
      expect: () => [
        readyState().copyWith(submitting: true),
        readyState().copyWith(checkout: () => checkout),
        readyState().copyWith(
          checkout: () => checkout,
          orderStatus: () => FiatOrderStatus.success,
        ),
      ],
    );

    test('stops following an order once the buyer opens another', () async {
      final first = StreamController<FiatOrderStatus>();
      final second = StreamController<FiatOrderStatus>();
      final secondCheckout = FiatCheckout(
        providerId: 'transak',
        providerName: 'Transak',
        orderId: 'order-2',
        url: checkout.url,
      );
      final checkouts = [checkout, secondCheckout];
      when(mocks.createCheckout).thenAnswer((_) async => checkouts.removeAt(0));
      when(() => mocks.repository.watchOrder(checkout)).thenAnswer(
        (_) => first.stream,
      );
      when(() => mocks.repository.watchOrder(secondCheckout)).thenAnswer(
        (_) => second.stream,
      );
      final bloc = mocks.bloc()
        ..add(const FiatOnrampStarted(signedIn: true))
        ..add(const FiatOnrampAmountChanged('100'));
      await pumpEventQueue();
      expect(bloc.state.canSubmit, isTrue);

      bloc.add(const FiatOnrampSubmitted());
      await pumpEventQueue();
      expect(first.hasListener, isTrue);
      bloc
        ..add(const FiatOnrampOrderDismissed())
        ..add(const FiatOnrampSubmitted());
      await pumpEventQueue();

      expect(bloc.state.checkout, secondCheckout);
      expect(first.hasListener, isFalse);
      expect(second.hasListener, isTrue);
      await bloc.close();
      expect(second.hasListener, isFalse);
    });
  });

  blocTest<FiatOnrampBloc, FiatOnrampState>(
    'signing out drops the receive addresses and the order',
    build: () => mocks.bloc(),
    seed: () => readyState().copyWith(
      checkout: () => checkout,
      orderStatus: () => FiatOrderStatus.inProgress,
    ),
    act: (bloc) => bloc.add(const FiatOnrampSignInChanged(signedIn: false)),
    wait: _wait,
    expect: () => [
      readyState().copyWith(
        signedIn: false,
        addressesStatus: FiatOnrampLoadStatus.initial,
        addresses: () => null,
        address: () => null,
      ),
    ],
  );

  blocTest<FiatOnrampBloc, FiatOnrampState>(
    'dismissing a checkout that failed clears the failure',
    build: () => mocks.bloc(),
    seed: () => readyState().copyWith(checkoutFailure: () => _refusal),
    act: (bloc) => bloc.add(const FiatOnrampOrderDismissed()),
    expect: () => [readyState()],
  );

  test('closing while a checkout opens raises nothing', () async {
    final opening = Completer<FiatCheckout>();
    when(mocks.createCheckout).thenAnswer((_) => opening.future);
    final bloc = mocks.bloc()
      ..add(const FiatOnrampStarted(signedIn: true))
      ..add(const FiatOnrampAmountChanged('100'));
    await pumpEventQueue();
    expect(bloc.state.canSubmit, isTrue);

    bloc.add(const FiatOnrampSubmitted());
    await pumpEventQueue();
    expect(bloc.state.submitting, isTrue);
    await bloc.close();
    opening.complete(checkout);
    await pumpEventQueue();

    verifyNever(() => mocks.repository.watchOrder(any()));
  });
}
