import 'package:bloc_test/bloc_test.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../fixtures.dart';
import 'onramp_mocks.dart';

const _wait = Duration(milliseconds: 20);
const FiatOnrampLoadStatus _loading = FiatOnrampLoadStatus.loading;
const FiatOnrampLoadStatus _failed = FiatOnrampLoadStatus.failure;
const _refusal = FiatProviderRejected(
  providerId: 'transak',
  message: 'Minimum purchase is 30 EUR',
  statusCode: 400,
);

/// A state list whose first and last states are [first] and [last].
Matcher _startsAndEnds(FiatOnrampState first, FiatOnrampState last) =>
    isA<List<FiatOnrampState>>()
        .having((states) => states.first, 'first', first)
        .having((states) => states.last, 'last', last);

void main() {
  late OnrampMocks mocks;

  setUpAll(registerFallbacks);
  setUp(() => mocks = OnrampMocks());

  group('selecting a currency', () {
    final inUsd = offersOf('100', fiat: usd);

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'remembers it and prices it',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampFiatSelected(usd)),
      wait: _wait,
      expect: () => [
        readyState().copyWith(
          fiat: () => usd,
          offers: const [],
          selectedOffer: () => null,
        ),
        readyState().copyWith(
          fiat: () => usd,
          offersStatus: _loading,
          offers: const [],
          selectedOffer: () => null,
        ),
        readyState().copyWith(
          fiat: () => usd,
          offers: inUsd,
          selectedOffer: () => inUsd.first,
        ),
      ],
      verify: (_) {
        verify(() => mocks.preferences.saveFiatCode('USD')).called(1);
        verify(
          () => mocks.repository.offers(
            fiat: usd,
            asset: btc,
            amount: dec('100'),
          ),
        ).called(1);
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'uses it when it cannot be remembered',
      setUp: () => when(
        () => mocks.preferences.saveFiatCode(any()),
      ).thenThrow(Exception('no storage')),
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampFiatSelected(usd)),
      wait: _wait,
      errors: () => isEmpty,
      verify: (bloc) {
        expect(bloc.state.fiat, usd);
        expect(bloc.state.offers, inUsd);
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'that is selected already changes nothing',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampFiatSelected(eur)),
      wait: _wait,
      expect: () => const <FiatOnrampState>[],
      verify: (_) => verifyNever(() => mocks.preferences.saveFiatCode(any())),
    );
  });

  group('selecting an asset', () {
    final inEth = offersOf('100', asset: eth);

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'drops the last receive addresses, loads its own and prices it',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(FiatOnrampAssetSelected(eth.id)),
      wait: _wait,
      expect: () => _startsAndEnds(
        readyState().copyWith(
          asset: () => eth,
          offers: const [],
          selectedOffer: () => null,
          addressesStatus: FiatOnrampLoadStatus.initial,
          addresses: () => null,
          address: () => null,
        ),
        readyState().copyWith(
          asset: () => eth,
          offers: inEth,
          selectedOffer: () => inEth.first,
          addresses: () => addressesOf(eth),
          address: () => addressesOf(eth).keys.first,
        ),
      ),
      verify: (_) => verify(() => mocks.wallet.addressesFor(eth)).called(1),
    );

    for (final asset in [btc, trx]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        '${asset.id.id}, the current one or one not sold, changes nothing',
        build: () => mocks.bloc(),
        seed: readyState,
        act: (bloc) => bloc.add(FiatOnrampAssetSelected(asset.id)),
        wait: _wait,
        expect: () => const <FiatOnrampState>[],
      );
    }
  });

  group('changing the amount', () {
    final at200 = offersOf('200');
    final estimate = offersOf('200', estimate: true);

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'shows the estimate, then the offers',
      setUp: () => when(mocks.estimate).thenReturn(estimate),
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampAmountChanged('200')),
      wait: _wait,
      expect: () => [
        readyState().copyWith(amountText: '200'),
        readyState().copyWith(
          amountText: '200',
          offersStatus: _loading,
          offers: estimate,
          selectedOffer: () => estimate.first,
        ),
        readyState().copyWith(
          amountText: '200',
          offers: at200,
          selectedOffer: () => at200.first,
        ),
      ],
      verify: (_) => verify(
        () => mocks.repository.offers(
          fiat: eur,
          asset: btc,
          amount: dec('200'),
        ),
      ).called(1),
    );

    for (final withEstimate in [true, false]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'keeps the payment method the buyer chose '
        '${withEstimate ? 'with' : 'without'} an estimate',
        setUp: () =>
            when(mocks.estimate).thenReturn(withEstimate ? estimate : null),
        build: () => mocks.bloc(),
        seed: () => readyState().copyWith(
          selectedOffer: () => readyState().offers.last,
          chosenMethod: () => readyState().offers.last.method,
        ),
        act: (bloc) => bloc.add(const FiatOnrampAmountChanged('200')),
        wait: _wait,
        verify: (bloc) {
          expect(bloc.state.offers, at200);
          expect(bloc.state.selectedOffer, at200.last);
        },
      );
    }

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'keeps the payment method the buyer chose through an amount that is '
      'no amount',
      setUp: () => when(mocks.estimate).thenReturn(null),
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) async {
        bloc.add(FiatOnrampOfferSelected(offersOf('100').last));
        await Future<void>.delayed(_wait);
        bloc.add(const FiatOnrampAmountChanged(''));
        await Future<void>.delayed(_wait);
        bloc.add(const FiatOnrampAmountChanged('200'));
      },
      wait: _wait,
      verify: (bloc) => expect(bloc.state.selectedOffer, at200.last),
    );

    for (final text in ['', 'abc']) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'to "$text" clears the offers without asking for any',
        build: () => mocks.bloc(),
        seed: readyState,
        act: (bloc) => bloc.add(FiatOnrampAmountChanged(text)),
        wait: _wait,
        expect: () => [
          readyState().copyWith(amountText: text),
          readyState().copyWith(
            amountText: text,
            offersStatus: FiatOnrampLoadStatus.initial,
            offers: const [],
            selectedOffer: () => null,
          ),
        ],
        verify: (_) => verifyNever(mocks.offers),
      );
    }

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'quickly asks only for the last amount',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc
        ..add(const FiatOnrampAmountChanged('1'))
        ..add(const FiatOnrampAmountChanged('15'))
        ..add(const FiatOnrampAmountChanged('150')),
      wait: _wait,
      verify: (bloc) {
        final asked = verify(
          () => mocks.repository.offers(
            fiat: any(named: 'fiat'),
            asset: any(named: 'asset'),
            amount: captureAny(named: 'amount'),
          ),
        ).captured;
        expect(asked, [dec('150')]);
        expect(bloc.state.offers, offersOf('150'));
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'to one no offer takes reports the failure',
      setUp: () => when(mocks.offers).thenAnswer((_) async => throw _refusal),
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampAmountChanged('10')),
      wait: _wait,
      verify: (bloc) => expect(
        bloc.state,
        readyState().copyWith(
          amountText: '10',
          offersStatus: _failed,
          offers: const [],
          selectedOffer: () => null,
          failure: () => _refusal,
        ),
      ),
    );
  });

  group('selecting an offer', () {
    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'selects the offer for its payment method',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(FiatOnrampOfferSelected(offersOf('100').last)),
      expect: () => [
        readyState().copyWith(
          selectedOffer: () => readyState().offers.last,
          chosenMethod: () => readyState().offers.last.method,
        ),
      ],
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'for a payment method not offered changes nothing',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(
        FiatOnrampOfferSelected(
          FiatOffer(
            quote: quoteOf(
              paymentMethod('apple_pay'),
              asset: btc,
              fiatAmount: '100',
              crypto: '0.002',
            ),
          ),
        ),
      ),
      expect: () => const <FiatOnrampState>[],
    );
  });
}
