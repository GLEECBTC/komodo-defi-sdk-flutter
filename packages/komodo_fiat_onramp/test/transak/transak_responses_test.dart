import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_responses.dart';
import 'package:test/test.dart';

import '../fixtures.dart';

Map<String, Object?> _option(
  String id, {
  bool isActive = true,
  String? limitCurrency,
  Object? minAmount,
  Object? maxAmount,
}) => {
  'id': id,
  'name': 'Pay by $id',
  'isActive': isActive,
  'limitCurrency': ?limitCurrency,
  'minAmount': ?minAmount,
  'maxAmount': ?maxAmount,
};

Map<String, Object?> _fiat(
  String symbol, {
  bool isAllowed = true,
  List<Object?>? options,
}) => {
  'symbol': symbol,
  'name': 'Currency $symbol',
  'isAllowed': isAllowed,
  'paymentOptions': options ?? [_option('credit_debit_card')],
};

Map<String, Object?> _crypto(
  String symbol, {
  Object? network = const {'name': 'ethereum', 'chainId': '1'},
  bool isAllowed = true,
  bool? isSuspended,
  Object? address,
  Object? coinId,
}) => {
  'symbol': symbol,
  'name': 'Coin $symbol',
  'isAllowed': isAllowed,
  'isSuspended': ?isSuspended,
  'network': network,
  'address': ?address,
  'coinId': ?coinId,
};

Map<String, Object?> _quote({
  Object? fiatAmount = 100,
  Object? cryptoAmount = 0.0021,
  String? paymentMethod,
}) => {
  'response': {
    'fiatCurrency': 'EUR',
    'cryptoCurrency': 'BTC',
    'network': 'mainnet',
    'fiatAmount': ?fiatAmount,
    'cryptoAmount': ?cryptoAmount,
    'paymentMethod': ?paymentMethod,
  },
};

void main() {
  group('TransakFiat.listFrom', () {
    test('keeps allowed currencies with an active payment option', () {
      final fiats = TransakFiat.listFrom({
        'response': [
          _fiat(
            'EUR',
            options: [
              _option('credit_debit_card'),
              _option('apple_pay', isActive: false),
            ],
          ),
          _fiat('USD'),
          _fiat('GBP', isAllowed: false),
          _fiat('ZAR', options: [_option('sepa', isActive: false)]),
          _fiat('JPY', options: const []),
        ],
      });

      expect(fiats.map((fiat) => fiat.symbol), ['EUR', 'USD']);
      expect(fiats.first.name, 'Currency EUR');
      expect(fiats.first.paymentOptions.map((option) => option.id), [
        'credit_debit_card',
      ]);
    });

    test('skips entries it cannot read', () {
      final fiats = TransakFiat.listFrom({
        'response': [
          'EUR',
          null,
          <String, Object?>{},
          _fiat('eur'),
          _fiat('EURO'),
          {..._fiat('CHF'), 'paymentOptions': 'card'},
          {..._fiat('SEK'), 'name': null},
          _fiat(
            'NOK',
            options: [
              {..._option('card'), 'id': ''},
              'card',
            ],
          ),
          _fiat('USD'),
        ],
      });

      expect(fiats.map((fiat) => fiat.symbol), ['USD']);
    });

    test('throws a FormatException when there is no list', () {
      for (final reply in [
        <String, Object?>{},
        {'response': 'none'},
        {
          'response': {'EUR': true},
        },
      ]) {
        expect(
          () => TransakFiat.listFrom(reply),
          throwsFormatException,
          reason: '$reply',
        );
      }
    });
  });

  group('TransakPaymentOption.limitIn', () {
    TransakPaymentOption optionIn(
      String? currency, {
      Object? min = 30,
      Object? max = 3000,
    }) => TransakPaymentOption.activeIn([
      _option(
        'card',
        limitCurrency: currency,
        minAmount: min,
        maxAmount: max,
      ),
    ]).single;

    test('is the limit when it is stated in the fiat paid', () {
      expect(
        optionIn('EUR').limitIn('EUR'),
        FiatLimit(min: dec('30'), max: dec('3000')),
      );
      expect(
        optionIn('EUR', min: '30.5', max: '30.5').limitIn('EUR'),
        FiatLimit(min: dec('30.5'), max: dec('30.5')),
      );
    });

    test('is null in another currency or without a currency', () {
      expect(optionIn('USD').limitIn('EUR'), isNull);
      expect(optionIn(null).limitIn('EUR'), isNull);
    });

    test('is null without both ends or with min above max', () {
      expect(optionIn('EUR', min: null).limitIn('EUR'), isNull);
      expect(optionIn('EUR', max: 'lots').limitIn('EUR'), isNull);
      expect(optionIn('EUR', min: 3000, max: 30).limitIn('EUR'), isNull);
    });
  });

  group('transakListingsIn', () {
    test('reads the fixture catalogue', () {
      final listings = transakListingsIn(transakCryptoCurrenciesReply);

      expect(listings, hasLength(17));
      expect(
        listings,
        contains(
          const FiatAssetListing(
            code: 'USDT',
            network: 'ethereum',
            evmChainId: 1,
            contractAddress: '0xdac17f958d2ee523a2206206994597c13d831ec7',
            coinGeckoId: 'tether',
          ),
        ),
      );
      expect(
        listings,
        contains(
          const FiatAssetListing(
            code: 'BTC',
            network: 'mainnet',
            coinGeckoId: 'bitcoin',
          ),
        ),
      );
    });

    test('skips suspended and disallowed coins', () {
      final listings = transakListingsIn({
        'response': [
          _crypto('SUSP', isSuspended: true),
          _crypto('NOPE', isAllowed: false),
          _crypto('ETH', isSuspended: false),
          _crypto('USDC'),
        ],
      });

      expect(listings.map((listing) => listing.code), ['ETH', 'USDC']);
    });

    test('reads a chain id given as a number or as numeric text', () {
      final listings = transakListingsIn({
        'response': [
          _crypto('A', network: const {'name': 'polygon', 'chainId': 137}),
          _crypto('B', network: const {'name': 'polygon', 'chainId': '137'}),
          _crypto('C', network: const {'name': 'odd', 'chainId': 'x'}),
          _crypto('D', network: const {'name': 'mainnet'}),
        ],
      });

      expect(listings.map((listing) => listing.evmChainId), [
        137,
        137,
        null,
        null,
      ]);
    });

    test('reads the address and the CoinGecko id when they are text', () {
      final listings = transakListingsIn({
        'response': [
          _crypto('A', address: '0xabc', coinId: 'a-coin'),
          _crypto('B', address: 42, coinId: ''),
          _crypto('C'),
        ],
      });

      expect(listings.map((listing) => listing.contractAddress), [
        '0xabc',
        null,
        null,
      ]);
      expect(listings.map((listing) => listing.coinGeckoId), [
        'a-coin',
        null,
        null,
      ]);
    });

    test('skips entries it cannot read', () {
      final listings = transakListingsIn({
        'response': [
          'BTC',
          null,
          _crypto(''),
          _crypto('A', network: 'ethereum'),
          _crypto('B', network: const {'chainId': '1'}),
          {..._crypto('C'), 'symbol': 3},
          _crypto('ETH'),
        ],
      });

      expect(listings.map((listing) => listing.code), ['ETH']);
    });

    test('throws a FormatException when there is no list', () {
      expect(
        () => transakListingsIn(const {'response': 'none'}),
        throwsFormatException,
      );
    });
  });

  group('TransakQuote.fromReply', () {
    test('reads numbers', () {
      final quote = TransakQuote.fromReply(
        _quote(paymentMethod: 'credit_debit_card'),
      );

      expect(quote.fiatCurrency, 'EUR');
      expect(quote.cryptoCurrency, 'BTC');
      expect(quote.network, 'mainnet');
      expect(quote.paymentMethod, 'credit_debit_card');
      expect(quote.fiatAmount, dec('100'));
      expect(quote.cryptoAmount, dec('0.0021'));
    });

    test('reads numeric text', () {
      final quote = TransakQuote.fromReply(
        _quote(fiatAmount: '100.5', cryptoAmount: '0.0021'),
      );

      expect(quote.fiatAmount, dec('100.5'));
      expect(quote.cryptoAmount, dec('0.0021'));
    });

    test('takes a reply that names no payment method', () {
      expect(TransakQuote.fromReply(_quote()).paymentMethod, isNull);
    });

    test('throws a FormatException for a quote that delivers nothing', () {
      for (final reply in [
        _quote(cryptoAmount: 0),
        _quote(cryptoAmount: '0'),
        _quote(cryptoAmount: null),
        _quote(cryptoAmount: 'lots'),
        _quote(fiatAmount: null),
        _quote(fiatAmount: 'abc'),
        <String, Object?>{},
        {'response': 'quote'},
      ]) {
        expect(
          () => TransakQuote.fromReply(reply),
          throwsFormatException,
          reason: '$reply',
        );
      }
    });
  });

  group('transakWidgetUrlIn', () {
    test('is the widget URL in the reply', () {
      const url = 'https://global.transak.com?apiKey=key&sessionId=session';

      expect(
        transakWidgetUrlIn(const {
          'data': {'widgetUrl': url},
        }),
        Uri.parse(url),
      );
    });

    test('throws a FormatException without a readable URL', () {
      for (final reply in [
        <String, Object?>{},
        {'widgetUrl': 'https://global.transak.com'},
        {
          'data': {'widgetUrl': 3},
        },
        {
          'data': {'widgetUrl': 'http://[::1'},
        },
      ]) {
        expect(
          () => transakWidgetUrlIn(reply),
          throwsFormatException,
          reason: '$reply',
        );
      }
    });
  });
}
