// Using relative imports in this "package" to make it easier to track external
// dependencies when moving or copying this "package" to another project.

// TODO: look into custom exception types or justifying the current approach.
// ignore_for_file: avoid_catches_without_on_clauses

import 'package:decimal/decimal.dart';
import 'package:komodo_cex_market_data/komodo_cex_market_data.dart';
import 'package:komodo_cex_market_data/src/common/shared_fetch.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:logging/logging.dart';

// Declaring constants here to make this easier to copy & move around
/// The base URL for the Binance API.
List<String> get binanceApiEndpoint => [
  'https://api.binance.com/api/v3',
  'https://api.binance.us/api/v3',
];

/// A repository class for interacting with the Binance API.
/// This class provides methods to fetch legacy tickers and OHLC candle data.
class BinanceRepository implements CexRepository {
  /// Creates a new [BinanceRepository] instance.
  BinanceRepository({
    required IBinanceProvider binanceProvider,
    bool enableMemoization = true,
    DateTime Function() clock = DateTime.now,
  }) : _binanceProvider = binanceProvider,
       _idResolutionStrategy = BinanceIdResolutionStrategy(),
       _enableMemoization = enableMemoization,
       _markets = RetryingMemoizer(name: 'Binance coin list', clock: clock);

  final IBinanceProvider _binanceProvider;
  final IdResolutionStrategy _idResolutionStrategy;
  final bool _enableMemoization;

  static final Logger _logger = Logger('BinanceRepository');

  /// Priority order of USD stablecoins for fallback selection
  /// Ordered from most liquid/preferred to least preferred
  static const List<String> _usdStablecoinPriority = [
    'USDT', // Tether - most liquid
    'USDC', // USD Coin - most regulated
    'BUSD', // Binance USD - native to Binance
    'FDUSD', // First Digital USD
    'TUSD', // TrueUSD
    'USDP', // Pax Dollar
    'DAI', // MakerDAO DAI
    'LUSD', // Liquity USD
    'GUSD', // Gemini Dollar
    'SUSD', // Synthetix USD
    'FEI', // Fei USD
  ];

  /// Keeps only a successful fetch, so an app started offline is not left
  /// without Binance for the whole session.
  final RetryingMemoizer<_SpotMarkets> _markets;

  /// The status of a pair that trades now.
  static const _tradingStatus = 'TRADING';

  /// Get the USD stablecoin priority configuration
  /// Returns a list of USD stablecoins ordered by preference for fallback selection
  static List<String> get usdStablecoinPriority =>
      List.unmodifiable(_usdStablecoinPriority);

  @override
  Future<List<CexCoin>> getCoinList() async => (await _getMarkets()).coins;

  Future<_SpotMarkets> _getMarkets() {
    if (_enableMemoization) {
      return _markets.runOnce(_fetchMarkets);
    } else {
      // Warning: Direct API calls without memoization can lead to API
      // rate limiting and unnecessary network requests. Use this mode sparingly
      return _fetchMarkets();
    }
  }

  /// Internal method to fetch coin list data from the API.
  Future<_SpotMarkets> _fetchMarkets() async {
    Exception? lastException;
    // Try primary endpoint first, fallback to secondary on failure
    for (final baseUrl in binanceApiEndpoint) {
      try {
        final exchangeInfo = await _binanceProvider.fetchExchangeInfoReduced(
          baseUrl: baseUrl,
        );
        final markets = _convertSymbolsToMarkets(exchangeInfo);
        // A geo-blocked endpoint (HTTP 451) answers with no symbols; the next
        // endpoint may still serve this user.
        if (markets.coins.isEmpty) {
          throw Exception('Binance lists no tradable symbols at $baseUrl');
        }
        return markets;
      } catch (e) {
        _logger.fine('No Binance coin list from $baseUrl: $e');
        lastException = e is Exception ? e : Exception(e.toString());
      }
    }
    throw lastException ?? Exception('All endpoints failed');
  }

  CexCoin _binanceCoin(String baseCoinAbbr, String quoteCoinAbbr) {
    return CexCoin(
      id: baseCoinAbbr,
      symbol: baseCoinAbbr,
      name: baseCoinAbbr,
      currencies: <String>{quoteCoinAbbr},
      source: 'binance',
    );
  }

  @override
  Future<CoinOhlc> getCoinOhlc(
    AssetId assetId,
    QuoteCurrency quoteCurrency,
    GraphInterval interval, {
    DateTime? startAt,
    DateTime? endAt,
    int? limit,
  }) async {
    final symbol = await _pairSymbol(
      assetId,
      quoteCurrency,
      tradingOnly: false,
    );
    return _fetchKlines(
      symbol,
      interval,
      startAt: startAt,
      endAt: endAt,
      limit: limit,
    );
  }

  Future<CoinOhlc> _fetchKlines(
    String symbol,
    GraphInterval interval, {
    DateTime? startAt,
    DateTime? endAt,
    int? limit,
  }) async {
    final startUnixTimestamp = startAt?.millisecondsSinceEpoch;
    final endUnixTimestamp = endAt?.millisecondsSinceEpoch;
    final intervalAbbreviation = interval.toAbbreviation();

    // Try primary endpoint first, fallback to secondary on failure
    Exception? lastException;
    for (final baseUrl in binanceApiEndpoint) {
      try {
        return await _binanceProvider.fetchKlines(
          symbol,
          intervalAbbreviation,
          startUnixTimestampMilliseconds: startUnixTimestamp,
          endUnixTimestampMilliseconds: endUnixTimestamp,
          limit: limit,
          baseUrl: baseUrl,
        );
      } catch (e) {
        lastException = e is Exception ? e : Exception(e.toString());
      }
    }
    throw lastException ?? Exception('All endpoints failed');
  }

  @override
  String resolveTradingSymbol(AssetId assetId) {
    return _idResolutionStrategy.resolveTradingSymbol(assetId);
  }

  @override
  bool canHandleAsset(AssetId assetId) {
    return _idResolutionStrategy.canResolve(assetId);
  }

  @override
  Future<Decimal> getCoinFiatPrice(
    AssetId assetId, {
    DateTime? priceDate,
    QuoteCurrency fiatCurrency = Stablecoin.usdt,
  }) async {
    final symbol = await _pairSymbol(
      assetId,
      fiatCurrency,
      tradingOnly: priceDate == null,
    );

    final endAt = priceDate ?? DateTime.now();
    final startAt = endAt.subtract(const Duration(days: 1));

    final ohlcData = await _fetchKlines(
      symbol,
      GraphInterval.oneDay,
      startAt: startAt,
      endAt: endAt,
      limit: 1,
    );
    final candle = ohlcData.ohlc.firstOrNull;
    if (candle != null) return candle.closeDecimal;

    // A pair has no candles from before it listed or after it halted, so
    // asking again cannot price that day. A pair that trades always has one.
    if (priceDate != null) {
      throw UnsupportedError(
        'Binance has no $symbol candle between $startAt and $endAt',
      );
    }
    throw StateError('Binance returned no current candle for $symbol');
  }

  @override
  Future<Map<DateTime, Decimal>> getCoinFiatPrices(
    AssetId assetId,
    List<DateTime> dates, {
    QuoteCurrency fiatCurrency = Stablecoin.usdt,
  }) async {
    final symbol = await _pairSymbol(assetId, fiatCurrency, tradingOnly: false);

    if (dates.isEmpty) {
      return {};
    }

    final sortedDates = List.of(dates)..sort();
    final startDate = sortedDates.first.add(const Duration(days: -2));
    final endDate = sortedDates.last.add(const Duration(days: 2));
    final daysDiff = endDate.difference(startDate).inDays;

    final result = <DateTime, Decimal>{};

    for (var i = 0; i <= daysDiff; i += 500) {
      final batchStartDate = startDate.add(Duration(days: i));
      final batchEndDate = i + 500 > daysDiff
          ? endDate
          : startDate.add(Duration(days: i + 500));

      final ohlcData = await _fetchKlines(
        symbol,
        GraphInterval.oneDay,
        startAt: batchStartDate,
        endAt: batchEndDate,
      );

      final batchResult = ohlcData.ohlc.fold<Map<DateTime, Decimal>>({}, (
        map,
        ohlc,
      ) {
        final dateUtc = DateTime.fromMillisecondsSinceEpoch(
          ohlc.closeTimeMs,
          isUtc: true,
        );
        map[DateTime.utc(dateUtc.year, dateUtc.month, dateUtc.day)] =
            ohlc.closeDecimal;
        return map;
      });

      result.addAll(batchResult);
    }

    return result;
  }

  @override
  Future<Decimal> getCoin24hrPriceChange(
    AssetId assetId, {
    QuoteCurrency fiatCurrency = Stablecoin.usdt,
  }) async {
    final symbol = await _pairSymbol(assetId, fiatCurrency, tradingOnly: true);

    // Try primary endpoint first, fallback to secondary on failure
    Exception? lastException;
    for (final baseUrl in binanceApiEndpoint) {
      try {
        final tickerData = await _binanceProvider.fetch24hrTicker(
          symbol,
          baseUrl: baseUrl,
        );
        return tickerData.priceChangePercent;
      } catch (e) {
        lastException = e is Exception ? e : Exception(e.toString());
      }
    }
    throw lastException ?? Exception('All endpoints failed');
  }

  /// The Binance symbol, such as `BTCUSDT`, of the pair that prices
  /// [assetId] in [quoteCurrency].
  ///
  /// A current price or 24-hour change needs a pair that trades now
  /// ([tradingOnly]). A halted pair still allows spot trading, but it has no
  /// candle for today and its 24-hour ticker is frozen at the halt. Its older
  /// candles still serve history.
  ///
  /// Throws [ArgumentError] when Binance lists no such pair, and
  /// [UnsupportedError] when it lists one but none of them trade.
  Future<String> _pairSymbol(
    AssetId assetId,
    QuoteCurrency quoteCurrency, {
    required bool tradingOnly,
  }) async {
    final tradingSymbol = resolveTradingSymbol(assetId);
    final baseTicker = tradingSymbol.toUpperCase();

    final markets = await _getMarkets();
    final coin = markets.coins.firstWhere(
      (c) => c.id.toUpperCase() == baseTicker,
      orElse: () => throw ArgumentError.value(
        tradingSymbol,
        'assetId',
        'Asset not found',
      ),
    );

    final listedQuote = _getEffectiveQuoteCurrency(
      coin.currencies,
      quoteCurrency,
    );
    if (listedQuote == null) {
      throw ArgumentError(
        'No suitable quote currency available for $tradingSymbol with '
        'requested ${quoteCurrency.symbol}',
      );
    }

    final quote = tradingOnly
        ? _getEffectiveQuoteCurrency(
            markets.tradingQuotes[coin.id] ?? const <String>{},
            quoteCurrency,
          )
        : listedQuote;
    if (quote == null) {
      throw UnsupportedError(
        'No $tradingSymbol pair for ${quoteCurrency.symbol} trades on '
        'Binance now',
      );
    }

    if (baseTicker == quote.toUpperCase()) {
      throw ArgumentError.value(
        quote,
        'quoteCurrency',
        'Base and quote coin tickers cannot be the same',
      );
    }
    return '$baseTicker${quote.toUpperCase()}';
  }

  _SpotMarkets _convertSymbolsToMarkets(
    BinanceExchangeInfoResponseReduced exchangeInfo,
  ) {
    final coins = <String, CexCoin>{};
    final tradingQuotes = <String, Set<String>>{};
    for (final symbol in exchangeInfo.symbols) {
      final baseAsset = symbol.baseAsset;
      final quoteAsset = symbol.quoteAsset;

      // TODO(Anon): Decide if this belongs at the repository level considering
      // that the repository should provide and transform data as required
      // without implementing business logic (or make it an optional parameter).
      if (!symbol.isSpotTradingAllowed) {
        continue;
      }

      if (!coins.containsKey(baseAsset)) {
        coins[baseAsset] = _binanceCoin(baseAsset, quoteAsset);
      } else {
        coins[baseAsset] = coins[baseAsset]!.copyWith(
          currencies: {...coins[baseAsset]!.currencies, quoteAsset},
        );
      }

      // A halted pair (BREAK, HALT, ...) keeps isSpotTradingAllowed.
      if (symbol.status == _tradingStatus) {
        tradingQuotes.putIfAbsent(baseAsset, () => <String>{}).add(quoteAsset);
      }
    }
    return _SpotMarkets(
      coins: coins.values.toList(),
      tradingQuotes: tradingQuotes,
    );
  }

  /// Find the best available USD stablecoin among [quotes]
  /// Returns null if none of them is a USD stablecoin
  String? _findBestUsdStablecoin(Set<String> quotes) {
    for (final stablecoin in _usdStablecoinPriority) {
      if (quotes.contains(stablecoin)) {
        return stablecoin;
      }
    }
    return null;
  }

  /// Get the effective quote currency among a coin's [quotes], with fallback
  /// logic. For USD/USDT requests, tries to find the best available USD
  /// stablecoin
  String? _getEffectiveQuoteCurrency(
    Set<String> quotes,
    QuoteCurrency quoteCurrency,
  ) {
    final originalQuote = quoteCurrency.binanceId.toUpperCase();

    // If the coin directly supports the requested quote currency, use it
    if (quotes.contains(originalQuote)) {
      return originalQuote;
    }

    // Special handling for USD and USD stablecoins
    final isUsdRequest =
        quoteCurrency.symbol.toUpperCase() == 'USD' ||
        (quoteCurrency.isStablecoin &&
            quoteCurrency.maybeWhen(
              stablecoin: (_, __, underlying) =>
                  underlying.symbol.toUpperCase() == 'USD',
              orElse: () => false,
            ));

    if (isUsdRequest) {
      // Try to find any available USD stablecoin for this coin
      return _findBestUsdStablecoin(quotes);
    }

    // For non-USD currencies, no fallback - must have exact match
    return null;
  }

  @override
  Future<bool> supports(
    AssetId assetId,
    QuoteCurrency fiatCurrency,
    PriceRequestType requestType,
  ) async {
    try {
      // If resolveTradingSymbol throws, treat as unsupported
      await _pairSymbol(
        assetId,
        fiatCurrency,
        tradingOnly: requestType != PriceRequestType.priceHistory,
      );
      return true;
    } on ArgumentError {
      return false;
    } on UnsupportedError {
      return false;
    }
  }

  @override
  void dispose() {
    // No resources to dispose in this implementation
  }
}

/// What one exchangeInfo response says about Binance's spot pairs.
class _SpotMarkets {
  const _SpotMarkets({required this.coins, required this.tradingQuotes});

  /// Every coin with a spot pair, whatever the pair's status.
  final List<CexCoin> coins;

  /// For each base asset, the quote assets of its pairs that trade now.
  final Map<String, Set<String>> tradingQuotes;
}
