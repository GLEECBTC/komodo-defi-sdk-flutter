import 'package:bloc_test/bloc_test.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

import '../fixtures.dart';
import 'onramp_mocks.dart';

const _wait = Duration(milliseconds: 20);
const FiatOnrampLoadStatus _ready = FiatOnrampLoadStatus.ready;
const FiatOnrampLoadStatus _loading = FiatOnrampLoadStatus.loading;
const FiatOnrampLoadStatus _failed = FiatOnrampLoadStatus.failure;
const _refusal = FiatProviderRejected(
  providerId: 'transak',
  message: 'Minimum purchase is 30 EUR',
  statusCode: 400,
);

void main() {
  late OnrampMocks mocks;

  setUpAll(registerFallbacks);
  setUp(() => mocks = OnrampMocks());

  group('started', () {
    final catalogue = FiatOnrampState(
      catalogueStatus: _ready,
      fiats: const [usd, eur],
      assets: [btc, eth],
      fiat: usd,
      asset: btc,
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      "loads the currencies and the wallet's assets that are sold",
      build: () => mocks.bloc(),
      act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: false)),
      wait: _wait,
      expect: () => [
        const FiatOnrampState(catalogueStatus: _loading),
        catalogue,
      ],
      verify: (_) {
        final asked = verify(
          () => mocks.repository.purchasableAssets(captureAny()),
        ).captured;
        expect(asked.single, [btc, eth, trx]);
        verifyNever(() => mocks.wallet.addressesFor(any()));
        verifyNever(mocks.offers);
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'picks the saved currency',
      setUp: () =>
          when(mocks.preferences.fiatCode).thenAnswer((_) async => 'EUR'),
      build: () => mocks.bloc(),
      act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: false)),
      wait: _wait,
      expect: () => [
        const FiatOnrampState(catalogueStatus: _loading),
        catalogue.copyWith(fiat: () => eur),
      ],
    );

    for (final (label, Future<String?> Function() saved) in [
      ('one not offered', () async => 'ZAR'),
      ('none it can read', () async => throw Exception('no storage')),
    ]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'picks the first currency when the saved one is $label',
        setUp: () => when(
          mocks.preferences.fiatCode,
        ).thenAnswer((_) => saved()),
        build: () => mocks.bloc(),
        act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: false)),
        wait: _wait,
        verify: (bloc) => expect(bloc.state, catalogue),
      );
    }

    for (final (wanted, expected) in [
      (eth, eth),
      (trx, btc),
    ]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'asked to start at ${wanted.id.id}, starts at ${expected.id.id}',
        build: () => mocks.bloc(),
        act: (bloc) => bloc.add(
          FiatOnrampStarted(signedIn: false, initialAsset: wanted.id),
        ),
        wait: _wait,
        verify: (bloc) => expect(bloc.state.asset, expected),
      );
    }

    for (final (label, setUpFailure, failure) in [
      (
        'currencies',
        () => when(
          mocks.repository.fiatCurrencies,
        ).thenAnswer((_) async => throw _refusal),
        _refusal as FiatOnrampFailure,
      ),
      (
        'assets',
        () =>
            when(
              () => mocks.repository.purchasableAssets(any()),
            ).thenAnswer(
              (_) async => throw const FiatProviderUnavailable(
                credentialsRejected: true,
              ),
            ),
        const FiatProviderUnavailable(credentialsRejected: true),
      ),
      (
        "wallet's assets",
        () => when(mocks.wallet.assets).thenThrow(Exception('locked')),
        const FiatProviderUnavailable(),
      ),
      (
        'currencies, when there are none,',
        () => when(mocks.repository.fiatCurrencies).thenAnswer((_) async => []),
        const FiatProviderUnavailable(),
      ),
      (
        'assets, when none is sold,',
        () => when(
          () => mocks.repository.purchasableAssets(any()),
        ).thenAnswer((_) async => []),
        const FiatProviderUnavailable(),
      ),
    ]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'fails to load the $label with the failure',
        setUp: setUpFailure,
        build: () => mocks.bloc(),
        act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: true)),
        wait: _wait,
        expect: () => [
          const FiatOnrampState(catalogueStatus: _loading, signedIn: true),
          FiatOnrampState(
            catalogueStatus: _failed,
            signedIn: true,
            failure: failure,
          ),
        ],
      );
    }

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'signed in, loads the receive addresses and selects the first',
      build: () => mocks.bloc(),
      act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: true)),
      wait: _wait,
      verify: (bloc) {
        expect(bloc.state.addressesStatus, _ready);
        expect(bloc.state.addresses, addressesOf(btc));
        expect(bloc.state.address, addressesOf(btc).keys.first);
        verify(() => mocks.wallet.addressesFor(btc)).called(1);
      },
    );

    for (final (label, Future<AssetPubkeys> Function() answer) in [
      ('cannot give them', () async => throw Exception('locked')),
      ('has none', () async => pubkeysOf(btc, const [])),
    ]) {
      blocTest<FiatOnrampBloc, FiatOnrampState>(
        'fails to load the addresses when the wallet $label',
        setUp: () => when(
          () => mocks.wallet.addressesFor(any()),
        ).thenAnswer((_) => answer()),
        build: () => mocks.bloc(),
        act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: true)),
        wait: _wait,
        verify: (bloc) {
          expect(bloc.state.addressesStatus, _failed);
          expect(bloc.state.address, isNull);
          expect(bloc.state.catalogueStatus, _ready);
        },
      );
    }

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'prices the amount typed once loaded',
      build: () => mocks.bloc(initialAmount: '100'),
      act: (bloc) => bloc.add(const FiatOnrampStarted(signedIn: true)),
      wait: _wait,
      verify: (bloc) {
        final offers = offersOf('100', fiat: usd);
        expect(bloc.state.offersStatus, _ready);
        expect(bloc.state.offers, offers);
        expect(bloc.state.selectedOffer, offers.first);
        expect(bloc.state.canSubmit, isTrue);
      },
    );
  });

  group('signing in', () {
    final signedOut = readyState().copyWith(
      signedIn: false,
      addressesStatus: FiatOnrampLoadStatus.initial,
      addresses: () => null,
      address: () => null,
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'loads the receive addresses',
      build: () => mocks.bloc(),
      seed: () => signedOut,
      act: (bloc) => bloc.add(const FiatOnrampSignInChanged(signedIn: true)),
      wait: _wait,
      expect: () => [
        signedOut.copyWith(signedIn: true),
        signedOut.copyWith(signedIn: true, addressesStatus: _loading),
        readyState(),
      ],
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      "again, as another wallet, loads that wallet's receive addresses",
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampSignInChanged(signedIn: true)),
      wait: _wait,
      expect: () => [
        signedOut.copyWith(signedIn: true),
        signedOut.copyWith(signedIn: true, addressesStatus: _loading),
        readyState(),
      ],
      verify: (_) => verify(() => mocks.wallet.addressesFor(any())).called(1),
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'out, when no wallet is signed in, changes nothing',
      build: () => mocks.bloc(),
      seed: () => signedOut,
      act: (bloc) => bloc.add(const FiatOnrampSignInChanged(signedIn: false)),
      wait: _wait,
      expect: () => const <FiatOnrampState>[],
    );
  });

  group('retrying', () {
    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'reloads a catalogue that failed',
      setUp: () {
        var calls = 0;
        when(mocks.repository.fiatCurrencies).thenAnswer(
          (_) async => ++calls == 1 ? throw _refusal : const [usd, eur],
        );
      },
      build: () => mocks.bloc(),
      act: (bloc) async {
        bloc.add(const FiatOnrampStarted(signedIn: false));
        await pumpEventQueue();
        expect(bloc.state.catalogueStatus, _failed);
        bloc.add(const FiatOnrampRetried());
      },
      wait: _wait,
      verify: (bloc) {
        expect(bloc.state.catalogueStatus, _ready);
        expect(bloc.state.failure, isNull);
        verify(mocks.repository.fiatCurrencies).called(2);
      },
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'reloads offers that failed',
      build: () => mocks.bloc(),
      seed: () => readyState().copyWith(
        offersStatus: _failed,
        offers: const [],
        selectedOffer: () => null,
        failure: () => _refusal,
      ),
      act: (bloc) => bloc.add(const FiatOnrampRetried()),
      wait: _wait,
      verify: (bloc) => expect(bloc.state, readyState()),
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'reloads receive addresses that failed',
      build: () => mocks.bloc(),
      seed: () => readyState().copyWith(
        addressesStatus: _failed,
        addresses: () => null,
        address: () => null,
      ),
      act: (bloc) => bloc.add(const FiatOnrampRetried()),
      wait: _wait,
      verify: (bloc) => expect(bloc.state, readyState()),
    );

    blocTest<FiatOnrampBloc, FiatOnrampState>(
      'reloads nothing that did not fail',
      build: () => mocks.bloc(),
      seed: readyState,
      act: (bloc) => bloc.add(const FiatOnrampRetried()),
      wait: _wait,
      expect: () => const <FiatOnrampState>[],
      verify: (_) {
        verifyNever(mocks.repository.fiatCurrencies);
        verifyNever(mocks.offers);
        verifyNever(() => mocks.wallet.addressesFor(any()));
      },
    );
  });
}
