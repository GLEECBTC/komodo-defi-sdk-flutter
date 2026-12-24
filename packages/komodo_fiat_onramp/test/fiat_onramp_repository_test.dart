import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import 'fake_fiat_provider.dart';
import 'fixtures.dart';

const _zar = FiatCurrency(code: 'ZAR', name: 'Rand');
const _jpy = FiatCurrency(code: 'JPY', name: 'Yen');
const _aud = FiatCurrency(code: 'AUD', name: 'Australian Dollar');

const _outage = FiatProviderUnavailable(providerId: 'a', statusCode: 503);
const _refusal = FiatProviderRejected(
  providerId: 'b',
  message: 'Not available in your region',
  statusCode: 400,
);
const _keyRefused = FiatProviderUnavailable(
  providerId: 'b',
  statusCode: 401,
  credentialsRejected: true,
);

void main() {
  late FakeFiatProvider a;
  late FakeFiatProvider b;
  late FiatOnrampRepository repository;

  setUp(() {
    a = FakeFiatProvider('a');
    b = FakeFiatProvider('b');
    repository = FiatOnrampRepository(providers: [a, b]);
  });

  group('fiatCurrencies', () {
    test("are every provider's currencies once each: USD, EUR and GBP "
        'first, then by code', () async {
      a.fiats = [_zar, eur, _jpy];
      b.fiats = [gbp, usd, _aud, eur];

      expect(await repository.fiatCurrencies(), [
        usd,
        eur,
        gbp,
        _aud,
        _jpy,
        _zar,
      ]);
    });

    test('put the preferred currencies given first', () async {
      a.fiats = [usd, _zar, eur, gbp];
      repository = FiatOnrampRepository(
        providers: [a],
        preferredFiatCodes: const ['ZAR', 'GBP'],
      );

      expect(await repository.fiatCurrencies(), [_zar, gbp, eur, usd]);
    });

    test('leave out a provider that fails', () async {
      a.failures['fiatCurrencies'] = () => throw _outage;
      b.fiats = [eur];

      expect(await repository.fiatCurrencies(), [eur]);
    });

    test("leave out a provider's own fault", () async {
      a.failures['fiatCurrencies'] = () => throw StateError('broken');
      b.fiats = [eur];

      expect(await repository.fiatCurrencies(), [eur]);
    });

    test('when every provider fails, give a refusal over an outage', () async {
      for (final providers in [
        [a, b],
        [b, a],
      ]) {
        a.failures['fiatCurrencies'] = () => throw _outage;
        b.failures['fiatCurrencies'] = () => throw _refusal;

        await expectLater(
          FiatOnrampRepository(providers: providers).fiatCurrencies(),
          throwsA(_refusal),
        );
      }
    });

    test('when every provider fails, give refused credentials over a plain '
        'outage', () async {
      for (final providers in [
        [a, b],
        [b, a],
      ]) {
        a.failures['fiatCurrencies'] = () => throw _outage;
        b.failures['fiatCurrencies'] = () => throw _keyRefused;

        await expectLater(
          FiatOnrampRepository(providers: providers).fiatCurrencies(),
          throwsA(_keyRefused),
        );
      }
    });

    test("turn a provider's own fault into its outage", () async {
      a.failures['fiatCurrencies'] = () => throw StateError('broken');

      await expectLater(
        FiatOnrampRepository(providers: [a]).fiatCurrencies(),
        throwsA(const FiatProviderUnavailable(providerId: 'a')),
      );
    });

    test('are an outage without providers', () async {
      await expectLater(
        FiatOnrampRepository(providers: const []).fiatCurrencies(),
        throwsA(isA<FiatProviderUnavailable>()),
      );
    });
  });

  group('purchasableAssets', () {
    final wallet = [
      for (final ticker in ['ETH', 'BTC', 'SOL', 'ATOM', 'USDT-ERC20'])
        registryAssets[ticker],
    ];

    test('are what any provider sells, in wallet order', () async {
      a.sells = {registryAssets['SOL'].id, registryAssets['ETH'].id};
      b.sells = {registryAssets['USDT-ERC20'].id, registryAssets['ETH'].id};

      expect(await repository.purchasableAssets(wallet), [
        registryAssets['ETH'],
        registryAssets['SOL'],
        registryAssets['USDT-ERC20'],
      ]);
      for (final provider in [a, b]) {
        expect(provider.callsTo('purchasableAssets'), [
          'purchasableAssets ETH,BTC,SOL,ATOM,USDT-ERC20',
        ]);
      }
    });

    test('are none when no provider sells any', () async {
      a.sells = {};
      b.sells = {};

      expect(await repository.purchasableAssets(wallet), isEmpty);
    });

    test('leave out a provider that fails', () async {
      a.failures['purchasableAssets'] = () => throw StateError('broken');
      b.sells = {registryAssets['BTC'].id};

      expect(await repository.purchasableAssets(wallet), [
        registryAssets['BTC'],
      ]);
    });

    test('when every provider fails, give the most telling failure', () async {
      a.failures['purchasableAssets'] = () => throw _outage;
      b.failures['purchasableAssets'] = () => throw _keyRefused;

      await expectLater(
        repository.purchasableAssets(wallet),
        throwsA(_keyRefused),
      );
    });
  });
}
