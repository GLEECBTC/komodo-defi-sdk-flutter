import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:komodo_cex_market_data/komodo_cex_market_data.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart' show retry;
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:test/test.dart';

part 'coingecko_current_prices_fakes.dart';

void main() {
  late _FakeCoinGecko api;
  late DateTime now;
  late CoinGeckoRepository repository;

  setUp(() {
    api = _FakeCoinGecko();
    now = _sampledAt;
    repository = CoinGeckoRepository(
      coinGeckoProvider: CoinGeckoCexProvider(),
      clock: () => now,
    );
  });

  Future<T> online<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => api.client);

  Future<Decimal> price(String id, {QuoteCurrency quote = Stablecoin.usdt}) =>
      online(
        () => repository.getCoinFiatPrice(_asset(id), fiatCurrency: quote),
      );

  Future<Decimal> change(String id) =>
      online(() => repository.getCoin24hrPriceChange(_asset(id)));

  group('CoinGeckoRepository current prices', () {
    test('lookups that arrive together share one request', () async {
      final results = await Future.wait([
        price('komodo'),
        price('bitcoin'),
        change('komodo'),
      ]);

      expect(results, [_kmdPrice, _btcPrice, _kmdChange]);
      expect(api.priceRequests, hasLength(1));
      final query = api.priceRequests.single.queryParameters;
      expect(query['ids']!.split(','), unorderedEquals(['komodo', 'bitcoin']));
      expect(query, containsPair('vs_currencies', 'usd'));
      expect(query, containsPair('include_24hr_change', 'true'));
      expect(query, containsPair('include_last_updated_at', 'true'));
    });

    test('lookups through the fallback mixin share one request', () async {
      final manager = _FallbackManager([repository]);

      final prices = await online(
        () => Future.wait([
          for (final id in ['komodo', 'bitcoin'])
            manager.tryRepositoriesInOrder(
              _asset(id),
              Stablecoin.usdt,
              PriceRequestType.currentPrice,
              (repo) => repo.getCoinFiatPrice(_asset(id)),
              'fiatPrice',
            ),
        ]),
      );

      expect(prices, [_kmdPrice, _btcPrice]);
      expect(api.priceRequests, hasLength(1));
    });

    test('reuses answers for five minutes, then asks again', () async {
      await price('komodo');
      now = now.add(const Duration(minutes: 4, seconds: 59));
      await price('komodo');
      await change('komodo');
      expect(api.priceRequests, hasLength(1));

      now = now.add(const Duration(seconds: 1));
      await price('komodo');
      expect(api.priceRequests, hasLength(2));
    });

    test('a request also renews the coins looked up lately', () async {
      await price('komodo');
      now = now.add(const Duration(minutes: 1));
      await price('bitcoin');
      expect(
        api.priceRequests.last.queryParameters['ids']!.split(','),
        unorderedEquals(['bitcoin', 'komodo']),
      );

      // The second request renewed KMD, so its answer is still fresh.
      now = now.add(const Duration(minutes: 4, seconds: 30));
      expect(await price('komodo'), _kmdPrice);
      expect(api.priceRequests, hasLength(2));
    });

    test('refuses a price CoinGecko stopped updating', () async {
      final outcomes = await _outcomes([
        price('marmara-credit-loops'),
        price('komodo'),
      ]);

      expect(outcomes, [isA<UnsupportedError>(), _kmdPrice]);
      expect(api.priceRequests, hasLength(1));
    });

    test('accepts a price updated within the hour', () async {
      api.prices
        ..['quiet-coin'] = _entry(0.5, updatedAgo: const Duration(minutes: 59))
        ..['dormant-coin'] = _entry(
          0.5,
          updatedAgo: const Duration(minutes: 61),
        );

      expect(await price('quiet-coin'), Decimal.parse('0.5'));
      await expectLater(price('dormant-coin'), throwsUnsupportedError);
    });

    test('one coin without a usable price does not fail the others', () async {
      api.prices['broken-coin'] = {..._entry(1), 'usd': null};

      final outcomes = await _outcomes([
        price('broken-coin'),
        price('unlisted-coin'),
        price('bitcoin'),
      ]);

      expect(outcomes, [
        isA<UnsupportedError>(),
        isA<UnsupportedError>(),
        _btcPrice,
      ]);
      expect(api.priceRequests, hasLength(1));
    });

    test('refuses a missing 24h change but serves the price', () async {
      api.prices['quiet-coin'] = _entry(0.5, change: null);

      expect(await price('quiet-coin'), Decimal.parse('0.5'));
      await expectLater(change('quiet-coin'), throwsUnsupportedError);
      expect(api.priceRequests, hasLength(1));
    });

    test('keeps quote currencies apart', () async {
      expect(await price('bitcoin', quote: FiatCurrency.eur), _btcPriceEur);
      expect(await price('bitcoin'), _btcPrice);

      expect(
        api.priceRequests.map((uri) => uri.queryParameters['vs_currencies']),
        ['eur', 'usd'],
      );
    });

    test('a failed request is not repeated until the cooldown ends', () async {
      api.statusCode = 429;
      await expectLater(
        price('komodo'),
        throwsA(
          isA<Exception>().having(
            (e) => '$e',
            'message',
            contains('Rate limit'),
          ),
        ),
      );

      now = now.add(const Duration(minutes: 4, seconds: 59));
      await expectLater(price('bitcoin'), throwsException);
      expect(api.priceRequests, hasLength(1));

      api.statusCode = 200;
      now = now.add(const Duration(seconds: 1));
      expect(await price('bitcoin'), _btcPrice);
      expect(api.priceRequests, hasLength(2));
    });

    test('a failed request reaches lookups in other error zones', () async {
      api
        ..statusCode = 500
        ..gate = Completer<void>();

      // RepositoryFallbackMixin runs each lookup inside `retry`, which gives
      // each attempt its own error zone.
      final lookups = [
        for (final id in ['komodo', 'bitcoin', 'ethereum'])
          retry(() => price(id), maxAttempts: 1),
      ];
      api.gate!.complete();

      expect(await _outcomes(lookups), everyElement(isException));
      expect(api.priceRequests, hasLength(1));
    });

    test('prices a past date from /history', () async {
      final price = await online(
        () => repository.getCoinFiatPrice(
          _asset('komodo'),
          priceDate: DateTime.utc(2026, 12, 1, 12),
        ),
      );

      expect(price, Decimal.parse('0.0039577'));
      expect(api.requests.single.path, '/api/v3/coins/komodo/history');
      expect(api.requests.single.queryParameters['date'], '2026-12-01');
    });
  });

  group('CoinGeckoCexProvider', () {
    test('asks /simple/price for at most 100 ids at a time', () async {
      final ids = [for (var i = 0; i < 250; i++) 'coin-$i'];
      for (final id in ids) {
        api.prices[id] = _entry(1);
      }

      final prices = await online(
        () => CoinGeckoCexProvider().fetchCoinPrices(ids),
      );

      expect(prices.keys, unorderedEquals(ids));
      expect(
        api.priceRequests.map(
          (uri) => uri.queryParameters['ids']!.split(',').length,
        ),
        [100, 100, 50],
      );
    });

    test('reads each coin with its update time and 24h change', () async {
      final prices = await online(
        () => CoinGeckoCexProvider().fetchCoinPrices([
          'komodo',
          'marmara-credit-loops',
        ]),
      );

      expect(prices['komodo']!.lastPrice, _kmdPrice);
      expect(prices['komodo']!.change24h, _kmdChange);
      expect(
        prices['marmara-credit-loops']!.lastUpdatedTimestamp,
        DateTime.utc(2026, 5, 12, 22, 24),
      );
      expect(prices['marmara-credit-loops']!.change24h, isNull);
    });

    test('asks /history for the UTC day of a local time', () async {
      // An instant whose local day differs from its UTC day wherever the
      // device is not on UTC itself.
      final ahead = !DateTime.utc(
        2026,
        12,
        17,
        12,
      ).toLocal().timeZoneOffset.isNegative;
      final instant = ahead
          ? DateTime.utc(2026, 12, 17, 23, 30)
          : DateTime.utc(2026, 12, 17, 0, 30);

      await online(
        () => CoinGeckoCexProvider().fetchCoinHistoricalMarketData(
          id: 'komodo',
          date: instant.toLocal(),
        ),
      );

      expect(api.requests.single.queryParameters['date'], '2026-12-17');
    });
  });
}
