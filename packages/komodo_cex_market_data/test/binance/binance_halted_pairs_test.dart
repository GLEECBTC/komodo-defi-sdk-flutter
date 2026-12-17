import 'package:decimal/decimal.dart';
import 'package:komodo_cex_market_data/komodo_cex_market_data.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:test/test.dart';

import 'binance_test_helpers.dart';

/// Serves [buildExchangeInfoWithHaltedPairs] and records every price request.
class _FakeBinance implements IBinanceProvider {
  final klinesRequests = <String>[];
  final tickerRequests = <String>[];

  /// What a symbol's klines request returns; a symbol without an entry gets
  /// one candle closing at 1.
  final klines = <String, CoinOhlc>{};

  @override
  Future<BinanceExchangeInfoResponseReduced> fetchExchangeInfoReduced({
    String? baseUrl,
  }) async => buildExchangeInfoWithHaltedPairs();

  @override
  Future<CoinOhlc> fetchKlines(
    String symbol,
    String interval, {
    int? startUnixTimestampMilliseconds,
    int? endUnixTimestampMilliseconds,
    int? limit,
    String? baseUrl,
  }) async {
    klinesRequests.add(symbol);
    return klines[symbol] ?? _candleClosingAt(Decimal.one);
  }

  @override
  Future<Binance24hrTicker> fetch24hrTicker(
    String symbol, {
    String? baseUrl,
  }) async {
    tickerRequests.add(symbol);
    return _ticker(symbol, Decimal.parse('2.5'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CoinOhlc _candleClosingAt(Decimal close) => CoinOhlc(
  ohlc: [
    Ohlc.binance(
      openTime: 1751500800000,
      open: close,
      high: close,
      low: close,
      close: close,
      closeTime: 1751587199999,
    ),
  ],
);

Binance24hrTicker _ticker(String symbol, Decimal changePercent) =>
    Binance24hrTicker(
      symbol: symbol,
      priceChange: Decimal.zero,
      priceChangePercent: changePercent,
      weightedAvgPrice: Decimal.one,
      prevClosePrice: Decimal.one,
      lastPrice: Decimal.one,
      lastQty: Decimal.one,
      bidPrice: Decimal.one,
      bidQty: Decimal.one,
      askPrice: Decimal.one,
      askQty: Decimal.one,
      openPrice: Decimal.one,
      highPrice: Decimal.one,
      lowPrice: Decimal.one,
      volume: Decimal.one,
      quoteVolume: Decimal.one,
      openTime: 0,
      closeTime: 0,
      firstId: 0,
      lastId: 0,
      count: 0,
    );

AssetId _asset(String ticker) => AssetId(
  id: ticker,
  name: ticker,
  symbol: AssetSymbol(assetConfigId: ticker),
  chainId: AssetChainId(chainId: 0),
  derivationPath: null,
  subClass: CoinSubClass.utxo,
);

void main() {
  late _FakeBinance binance;
  late BinanceRepository repository;
  final kmd = _asset('KMD');
  final partial = _asset('PARTIAL');

  setUp(() {
    binance = _FakeBinance();
    repository = BinanceRepository(binanceProvider: binance);
  });

  Future<bool> supports(AssetId asset, PriceRequestType requestType) =>
      repository.supports(asset, Stablecoin.usdt, requestType);

  group('BinanceRepository halted pairs', () {
    test('serve history but not a current price or 24h change', () async {
      expect(await supports(kmd, PriceRequestType.currentPrice), isFalse);
      expect(await supports(kmd, PriceRequestType.priceChange), isFalse);
      expect(await supports(kmd, PriceRequestType.priceHistory), isTrue);
      expect(
        await supports(_asset('BTC'), PriceRequestType.currentPrice),
        isTrue,
      );
      expect(
        (await repository.getCoinList()).map((coin) => coin.id),
        containsAll(['BTC', 'KMD', 'PARTIAL']),
      );
    });

    test('reject a current price without asking for candles', () async {
      await expectLater(
        repository.getCoinFiatPrice(kmd),
        throwsA(isA<UnsupportedError>()),
      );
      expect(binance.klinesRequests, isEmpty);
    });

    test('reject a 24h change without asking for the frozen ticker', () async {
      await expectLater(
        repository.getCoin24hrPriceChange(kmd),
        throwsA(isA<UnsupportedError>()),
      );
      expect(binance.tickerRequests, isEmpty);
    });

    test('still price a day from before the halt', () async {
      final close = Decimal.parse('0.0163');
      binance.klines['KMDUSDT'] = _candleClosingAt(close);

      final price = await repository.getCoinFiatPrice(
        kmd,
        priceDate: DateTime.utc(2025, 7, 4, 12),
      );
      final history = await repository.getCoinFiatPrices(kmd, [
        DateTime.utc(2025, 7, 3),
      ]);

      expect(price, close);
      expect(history, {DateTime.utc(2025, 7, 3): close});
      expect(binance.klinesRequests, everyElement('KMDUSDT'));
    });

    test('reject a day the pair has no candle for', () async {
      binance.klines['KMDUSDT'] = CoinOhlc(ohlc: []);

      await expectLater(
        repository.getCoinFiatPrice(kmd, priceDate: DateTime.utc(2026, 12, 17)),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('price a coin from another stablecoin pair that trades', () async {
      expect(await supports(partial, PriceRequestType.currentPrice), isTrue);
      expect(await supports(partial, PriceRequestType.priceChange), isTrue);

      expect(await repository.getCoinFiatPrice(partial), Decimal.one);
      expect(
        await repository.getCoin24hrPriceChange(partial),
        Decimal.parse('2.5'),
      );

      expect(binance.klinesRequests, ['PARTIALUSDC']);
      expect(binance.tickerRequests, ['PARTIALUSDC']);
    });

    test('keep the halted pair for history', () async {
      await repository.getCoinOhlc(
        partial,
        Stablecoin.usdt,
        GraphInterval.oneDay,
      );

      expect(binance.klinesRequests, ['PARTIALUSDT']);
    });
  });

  test('a trading pair without a current candle is a failure', () async {
    binance.klines['BTCUSDT'] = CoinOhlc(ohlc: []);

    // A failure, not a rejection: Binance may answer the next request.
    await expectLater(
      repository.getCoinFiatPrice(_asset('BTC')),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('BTCUSDT'),
        ),
      ),
    );
  });
}
