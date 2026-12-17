part of 'market_data_manager_test.dart';

final _kmdPrice = Decimal.parse('0.00398167');
final _kmdChange = Decimal.parse('-29.96');

AssetId _coin(String ticker) => AssetId(
  id: ticker,
  name: ticker,
  symbol: AssetSymbol(assetConfigId: ticker),
  chainId: AssetChainId(chainId: 0),
  derivationPath: null,
  subClass: CoinSubClass.utxo,
);

/// The Komodo feed while a batch of its tickers, KMD among them, has aged
/// out of the response.
class _FeedWithoutKmd implements IKomodoPriceProvider {
  @override
  Future<Map<String, AssetMarketInformation>> getKomodoPrices() async => {
    'BTC': AssetMarketInformation(
      ticker: 'BTC',
      lastPrice: Decimal.fromInt(50000),
      change24h: Decimal.one,
    ),
  };
}

/// Binance as it lists KMD since July 2025: every pair halted with spot
/// trading still allowed, no candles since, and a frozen 24-hour ticker.
class _HaltedKmdBinance implements IBinanceProvider {
  final priceRequests = <String>[];

  @override
  Future<BinanceExchangeInfoResponseReduced> fetchExchangeInfoReduced({
    String? baseUrl,
  }) async => BinanceExchangeInfoResponseReduced(
    timezone: 'UTC',
    serverTime: 0,
    symbols: [
      _symbol('BTC', 'USDT', 'TRADING'),
      for (final quote in ['USDT', 'BTC', 'ETH', 'BUSD'])
        _symbol('KMD', quote, 'BREAK'),
    ],
  );

  @override
  Future<CoinOhlc> fetchKlines(
    String symbol,
    String interval, {
    int? startUnixTimestampMilliseconds,
    int? endUnixTimestampMilliseconds,
    int? limit,
    String? baseUrl,
  }) async {
    priceRequests.add('klines $symbol');
    return const CoinOhlc(ohlc: []);
  }

  @override
  Future<Binance24hrTicker> fetch24hrTicker(
    String symbol, {
    String? baseUrl,
  }) async {
    priceRequests.add('ticker $symbol');
    final frozen = Decimal.parse('0.0163');
    return Binance24hrTicker(
      symbol: symbol,
      priceChange: Decimal.parse('0.0003'),
      priceChangePercent: Decimal.parse('1.875'),
      weightedAvgPrice: frozen,
      prevClosePrice: Decimal.zero,
      lastPrice: frozen,
      lastQty: Decimal.zero,
      bidPrice: Decimal.zero,
      bidQty: Decimal.zero,
      askPrice: Decimal.zero,
      askQty: Decimal.zero,
      openPrice: frozen,
      highPrice: frozen,
      lowPrice: frozen,
      volume: Decimal.zero,
      quoteVolume: Decimal.zero,
      openTime: 0,
      closeTime: 0,
      firstId: 0,
      lastId: 0,
      count: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  static SymbolReduced _symbol(String base, String quote, String status) =>
      SymbolReduced(
        symbol: '$base$quote',
        status: status,
        baseAsset: base,
        baseAssetPrecision: 8,
        quoteAsset: quote,
        quotePrecision: 8,
        quoteAssetPrecision: 8,
        isSpotTradingAllowed: true,
      );
}

/// Stands in for CoinGecko, the last source in line, which prices only KMD.
class _CoinGeckoStandIn extends Mock implements CexRepository {}

class _First extends Mock implements CexRepository {}

class _Second extends Mock implements CexRepository {}

class _Third extends Mock implements CexRepository {}

class _Fourth extends Mock implements CexRepository {}

void _stubSource(
  CexRepository repo, {
  required Future<Decimal> Function() answer,
  bool Function(AssetId asset)? supports,
}) {
  when(repo.getCoinList).thenAnswer((_) async => []);
  when(() => repo.supports(any(), any(), any())).thenAnswer(
    (invocation) async =>
        supports?.call(invocation.positionalArguments.first as AssetId) ?? true,
  );
  when(
    () => repo.getCoinFiatPrice(
      any(),
      priceDate: any(named: 'priceDate'),
      fiatCurrency: any(named: 'fiatCurrency'),
    ),
  ).thenAnswer((_) => answer());
  when(
    () => repo.getCoin24hrPriceChange(
      any(),
      fiatCurrency: any(named: 'fiatCurrency'),
    ),
  ).thenAnswer((_) => answer());
}

void _sourceCases() {
  group('price sources', () {
    final kmd = _coin('KMD');
    late _HaltedKmdBinance binance;
    late _CoinGeckoStandIn coinGecko;
    late CexMarketDataManager manager;
    late List<LogRecord> reports;
    late StreamSubscription<LogRecord> subscription;

    setUp(() async {
      binance = _HaltedKmdBinance();
      coinGecko = _CoinGeckoStandIn();
      _stubSource(
        coinGecko,
        answer: () async => _kmdPrice,
        supports: (asset) => asset.id == 'KMD',
      );
      when(
        () => coinGecko.getCoin24hrPriceChange(
          any(),
          fiatCurrency: any(named: 'fiatCurrency'),
        ),
      ).thenAnswer((_) async => _kmdChange);
      manager = CexMarketDataManager(
        priceRepositories: [
          KomodoPriceRepository(cexPriceProvider: _FeedWithoutKmd()),
          BinanceRepository(binanceProvider: binance),
          coinGecko,
        ],
      );
      await manager.init();
      reports = [];
      subscription = Logger.root.onRecord
          .where(
            (record) =>
                record.loggerName == 'RepositoryFallbackMixin' &&
                record.level == Level.INFO,
          )
          .listen(reports.add);
    });

    tearDown(() async {
      await subscription.cancel();
      await manager.dispose();
    });

    test('price KMD from CoinGecko when the feed leaves it out and Binance '
        'has halted it', () async {
      expect(await manager.maybeFiatPrice(kmd), _kmdPrice);
      expect(await manager.priceChange24h(kmd), _kmdChange);
      expect(binance.priceRequests, isEmpty);
    });

    test('ask CoinGecko again after it fails, not the halted pair', () async {
      var calls = 0;
      when(
        () => coinGecko.getCoinFiatPrice(
          any(),
          priceDate: any(named: 'priceDate'),
          fiatCurrency: any(named: 'fiatCurrency'),
        ),
      ).thenAnswer((_) async {
        if (calls++ == 0) throw Exception('HTTP 503');
        return _kmdPrice;
      });

      expect(await manager.maybeFiatPrice(kmd), _kmdPrice);
      expect(calls, 2);
      expect(binance.priceRequests, isEmpty);
    });

    test('report an asset no source supports once, at INFO', () async {
      expect(await manager.maybeFiatPrice(_coin('MCL')), isNull);
      expect(await manager.maybeFiatPrice(_coin('MCL')), isNull);

      expect(reports.map((record) => record.message), [
        'No price repository supports MCL/USDT for currentPrice',
      ]);
    });
  });

  test('a lookup reaches a fourth source after three fail', () async {
    final failing = <CexRepository>[_First(), _Second(), _Third()];
    for (final repo in failing) {
      _stubSource(repo, answer: () async => throw Exception('HTTP 503'));
    }
    final fourth = _Fourth();
    _stubSource(fourth, answer: () async => Decimal.fromInt(4));
    final manager = CexMarketDataManager(
      priceRepositories: [...failing, fourth],
    );
    await manager.init();
    addTearDown(manager.dispose);

    expect(await manager.maybeFiatPrice(_coin('BTC')), Decimal.fromInt(4));
    expect(await manager.fiatPrice(_coin('ETH')), Decimal.fromInt(4));
    expect(await manager.priceChange24h(_coin('BTC')), Decimal.fromInt(4));
  });
}
