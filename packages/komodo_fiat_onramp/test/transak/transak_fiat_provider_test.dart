import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import '../fixtures.dart';
import 'fake_transak_proxy.dart';

const _outage = FiatProviderUnavailable(providerId: 'transak');

void main() {
  late FakeTransakProxy proxy;
  late TransakFiatProvider transak;

  setUp(() {
    proxy = FakeTransakProxy();
    transak = transakOver(proxy);
  });

  test('is Transak', () {
    expect(transak.id, 'transak');
    expect(transak.name, 'Transak');
  });

  test('fiatCurrencies are the allowed currencies with a way to pay', () async {
    expect(await transak.fiatCurrencies(), const [
      FiatCurrency(code: 'EUR', name: 'Euro'),
      FiatCurrency(code: 'USD', name: 'US Dollar'),
    ]);
    final request = proxy.requests.single;
    expect(request.method, 'GET');
    expect(request.url.queryParameters, {
      'endpoint': TransakFiatProvider.fiatCurrenciesEndpoint,
      'is_test_mode': 'false',
    });
  });

  group('purchasableAssets', () {
    for (final (label, assets) in [
      ('with known ids', registryAssets),
      ('without known ids', standaloneAssets),
    ]) {
      test('are exactly the fixture assets Transak lists, built $label, in '
          'wallet order', () async {
        final wallet = assets.byTicker.values.toList();
        final listed = [
          for (final MapEntry(key: ticker, value: listing)
              in transakListingByTicker.entries)
            if (listing != null) ticker,
        ];

        final sold = await transak.purchasableAssets(wallet);
        final soldReversed = await transak.purchasableAssets(wallet.reversed);

        final tickerOf = {
          for (final MapEntry(:key, :value) in assets.byTicker.entries)
            value: key,
        };
        expect(sold.map((asset) => tickerOf[asset]), [
          for (final asset in wallet)
            if (listed.contains(tickerOf[asset])) tickerOf[asset],
        ]);
        expect(soldReversed, sold.reversed.toList());
      });
    }

    test('offer BTC and BTC-segwit, and a token only on its own chain, in '
        'the order given', () async {
      final wallet = [
        for (final ticker in [
          'USDT-ERC20',
          'BTC-segwit',
          'ETC',
          'BTC',
          'XAUT-PLG20',
          'USDT-TRC20',
          'TRX',
        ])
          registryAssets[ticker],
      ];

      expect(await transak.purchasableAssets(wallet), [
        registryAssets['USDT-ERC20'],
        registryAssets['BTC-segwit'],
        registryAssets['BTC'],
        registryAssets['USDT-TRC20'],
      ]);
    });
  });

  group('paymentMethods', () {
    test('are the active options, with limits only in the fiat paid', () async {
      final methods = await transak.paymentMethods(
        fiat: eur,
        asset: registryAssets['BTC'],
      );

      expect(methods, [
        FiatPaymentMethod(
          providerId: 'transak',
          providerName: 'Transak',
          id: 'credit_debit_card',
          name: 'Card Payment',
          limit: FiatLimit(min: dec('30'), max: dec('3000')),
        ),
        const FiatPaymentMethod(
          providerId: 'transak',
          providerName: 'Transak',
          id: 'sepa_bank_transfer',
          name: 'SEPA Bank Transfer',
        ),
      ]);
    });

    test('take limits stated as text', () async {
      final methods = await transak.paymentMethods(
        fiat: usd,
        asset: registryAssets['BTC'],
      );

      expect(methods.single.limit, FiatLimit(min: dec('30'), max: dec('3000')));
      expect(methods.single.providerName, 'Transak');
    });

    test('are none for a currency Transak does not take', () async {
      expect(
        await transak.paymentMethods(fiat: gbp, asset: registryAssets['BTC']),
        isEmpty,
      );
    });
  });

  group('quote', () {
    final card = paymentMethod('credit_debit_card');

    test('asks for exactly the currency, coin, network, method and '
        'amount', () async {
      final quote = await transak.quote(
        method: card,
        fiat: eur,
        asset: registryAssets['USDT-TRC20'],
        amount: dec('100.5'),
      );

      final request = proxy.requestsTo(TransakFiatProvider.quotesEndpoint);
      expect(request.single.method, 'GET');
      expect(request.single.url.queryParameters, {
        'endpoint': TransakFiatProvider.quotesEndpoint,
        'fiatCurrency': 'EUR',
        'cryptoCurrency': 'USDT',
        'network': 'tron',
        'paymentMethod': 'credit_debit_card',
        'fiatAmount': '100.5',
        'is_test_mode': 'false',
      });
      expect(
        quote,
        FiatQuote(
          method: card,
          fiat: eur,
          asset: registryAssets['USDT-TRC20'],
          fiatAmount: dec('100.5'),
          cryptoAmount: dec(quotedCryptoAmount),
        ),
      );
    });

    test('sends the amount as Decimal.toString', () async {
      for (final amount in ['100', '0.01', '1234.56789']) {
        await transak.quote(
          method: card,
          fiat: eur,
          asset: registryAssets['BTC'],
          amount: dec(amount),
        );
        final sent = proxy.requestsTo(TransakFiatProvider.quotesEndpoint).last;
        expect(sent.url.queryParameters['fiatAmount'], dec(amount).toString());
      }
    });

    test('takes a reply that does not name the payment method', () async {
      proxy.handlers[TransakFiatProvider.quotesEndpoint] = (request) => (
        200,
        FakeTransakProxy.echoQuote(request, changes: {'paymentMethod': null}),
      );

      final quote = await transak.quote(
        method: card,
        fiat: eur,
        asset: registryAssets['BTC'],
        amount: dec('100'),
      );

      expect(quote.cryptoAmount, dec(quotedCryptoAmount));
    });

    for (final changes in <Map<String, Object?>>[
      {'fiatCurrency': 'USD'},
      {'cryptoCurrency': 'ETH'},
      {'network': 'ethereum'},
      {'fiatAmount': 101},
      {'paymentMethod': 'sepa_bank_transfer'},
    ]) {
      test('refuses a quote for something else: $changes', () async {
        proxy.handlers[TransakFiatProvider.quotesEndpoint] = (request) =>
            (200, FakeTransakProxy.echoQuote(request, changes: changes));

        await expectLater(
          transak.quote(
            method: card,
            fiat: eur,
            asset: registryAssets['BTC'],
            amount: dec('100'),
          ),
          throwsA(_outage),
        );
      });
    }

    test('is unavailable for an asset Transak does not list', () async {
      await expectLater(
        transak.quote(
          method: card,
          fiat: eur,
          asset: registryAssets['TRX'],
          amount: dec('100'),
        ),
        throwsA(_outage),
      );
      expect(proxy.requestsTo(TransakFiatProvider.quotesEndpoint), isEmpty);
    });

    test("passes Transak's reason for refusing on to the caller", () async {
      proxy.handlers[TransakFiatProvider.quotesEndpoint] = (_) => (
        400,
        {
          'error': {
            'statusCode': 400,
            'name': 'Bad Request',
            'message': 'Minimum purchase is 30 EUR',
          },
        },
      );

      await expectLater(
        transak.quote(
          method: card,
          fiat: eur,
          asset: registryAssets['BTC'],
          amount: dec('10'),
        ),
        throwsA(
          const FiatProviderRejected(
            providerId: 'transak',
            message: 'Minimum purchase is 30 EUR',
            statusCode: 400,
          ),
        ),
      );
    });
  });

  group('catalogues', () {
    test('are asked for once and kept', () async {
      final btc = registryAssets['BTC'];
      await Future.wait([transak.fiatCurrencies(), transak.fiatCurrencies()]);
      await transak.paymentMethods(fiat: eur, asset: btc);
      await transak.purchasableAssets([btc]);
      await transak.purchasableAssets([btc]);
      await transak.quote(
        method: paymentMethod('credit_debit_card'),
        fiat: eur,
        asset: btc,
        amount: dec('100'),
      );

      expect(
        proxy.requestsTo(TransakFiatProvider.fiatCurrenciesEndpoint),
        hasLength(1),
      );
      expect(
        proxy.requestsTo(TransakFiatProvider.cryptoCurrenciesEndpoint),
        hasLength(1),
      );
    });

    test('are asked for again once they are older than their lifetime: '
        'Transak adds and drops currencies', () async {
      var now = DateTime.utc(2026, 12, 21, 15);
      final provider = transakOver(proxy, now: () => now);
      final btc = registryAssets['BTC'];
      await provider.fiatCurrencies();
      await provider.purchasableAssets([btc]);

      now = now.add(const Duration(minutes: 29));
      await provider.fiatCurrencies();
      await provider.purchasableAssets([btc]);
      expect(
        proxy.requestsTo(TransakFiatProvider.fiatCurrenciesEndpoint),
        hasLength(1),
      );

      now = now.add(const Duration(minutes: 1));
      await provider.fiatCurrencies();
      await provider.purchasableAssets([btc]);

      expect(
        proxy.requestsTo(TransakFiatProvider.fiatCurrenciesEndpoint),
        hasLength(2),
      );
      expect(
        proxy.requestsTo(TransakFiatProvider.cryptoCurrenciesEndpoint),
        hasLength(2),
      );
    });

    for (final (label, failing) in <(String, ProxyReply)>[
      ('an outage', (503, {'error': 'Transak is unreachable'})),
      ('an unreadable reply', (200, {'response': 'none'})),
    ]) {
      test('are asked for again after $label', () async {
        for (final endpoint in [
          TransakFiatProvider.fiatCurrenciesEndpoint,
          TransakFiatProvider.cryptoCurrenciesEndpoint,
        ]) {
          final working = proxy.handlers[endpoint]!;
          var calls = 0;
          proxy.handlers[endpoint] = (request) =>
              ++calls == 1 ? failing : working(request);
        }

        final unavailable = isA<FiatProviderUnavailable>();
        await expectLater(transak.fiatCurrencies(), throwsA(unavailable));
        await expectLater(
          transak.purchasableAssets([registryAssets['BTC']]),
          throwsA(unavailable),
        );

        expect(await transak.fiatCurrencies(), hasLength(2));
        expect(
          await transak.purchasableAssets([registryAssets['BTC']]),
          [registryAssets['BTC']],
        );
        expect(
          proxy.requestsTo(TransakFiatProvider.fiatCurrenciesEndpoint),
          hasLength(2),
        );
        expect(
          proxy.requestsTo(TransakFiatProvider.cryptoCurrenciesEndpoint),
          hasLength(2),
        );
      });
    }
  });
}
