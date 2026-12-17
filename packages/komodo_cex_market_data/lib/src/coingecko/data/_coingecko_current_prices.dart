part of 'coingecko_repository.dart';

/// CoinGecko's current prices and 24-hour changes, fetched with one
/// `/simple/price` request for every coin looked up at about the same time.
///
/// The keyless API allows a few requests a minute, so a request per lookup
/// runs out of quota on a refresh of many coins.
class _CurrentPrices {
  _CurrentPrices(this._provider, this._clock);

  final ICoinGeckoProvider _provider;
  final DateTime Function() _clock;
  final Map<String, _PriceBook> _books = {};

  /// How long an answer is reused, as for CoinPaprika's bulk tickers.
  static const _maxAge = Duration(minutes: 5);

  /// A failed request is not repeated for this long. Lookups rethrow its
  /// error meanwhile, so a rate-limited API is not asked again per coin.
  static const _failureCooldown = Duration(minutes: 5);

  /// Lookups that arrive this close together share a request. The wallet
  /// refreshes prices a dozen coins at a time.
  static const _batchWindow = Duration(milliseconds: 100);

  /// A request also renews every coin looked up within this window, so the
  /// next refresh of the same coins costs one request, not one per group.
  static const _recentLookup = Duration(minutes: 10);

  /// The oldest update accepted. CoinGecko updates a coin it tracks within
  /// minutes, but keeps the last price of one it no longer tracks, months
  /// old if need be. An hour leaves a wide margin for the first and refuses
  /// the second; it is twice the age at which the Komodo price feed leaves a
  /// ticker out.
  static const _maxUpdateAge = Duration(hours: 1);

  /// The current [vsCurrency] price data for the coin with CoinGecko id [id].
  ///
  /// Throws [UnsupportedError] when CoinGecko has no usable price for the
  /// coin or last updated it more than [_maxUpdateAge] ago, and rethrows the
  /// error of a failed request.
  Future<AssetMarketInformation> latest(String id, String vsCurrency) async {
    final coinId = id.toLowerCase();
    final book = _books.putIfAbsent(vsCurrency, _PriceBook.new);
    book.lastLookup[coinId] = _clock();

    final AssetMarketInformation? info;
    final cached = book.answers[coinId];
    if (cached != null && _isWithin(cached.at, _maxAge)) {
      info = cached.info;
    } else {
      var pending = book.inFlight[coinId];
      if (pending == null) {
        final failure = _coolingDown(book);
        if (failure != null) return failure.asFuture;
        pending = _join(book, vsCurrency, coinId);
      }
      final result = await pending;
      final error = result.asError;
      if (error != null) return error.asFuture;
      info = result.asValue!.value[coinId];
    }
    return _fresh(coinId, vsCurrency, info);
  }

  AssetMarketInformation _fresh(
    String id,
    String vsCurrency,
    AssetMarketInformation? info,
  ) {
    if (info == null) {
      throw UnsupportedError('CoinGecko has no $vsCurrency price for $id');
    }
    final updatedAt = info.lastUpdatedTimestamp;
    if (updatedAt == null) {
      throw UnsupportedError('CoinGecko gave no update time for $id');
    }
    // A device clock behind CoinGecko's counts as fresh.
    if (_clock().difference(updatedAt) > _maxUpdateAge) {
      throw UnsupportedError(
        'CoinGecko last updated $id at ${updatedAt.toIso8601String()}, '
        'more than ${_maxUpdateAge.inMinutes} minutes ago',
      );
    }
    return info;
  }

  /// Adds [id] to the request that the next [_batchWindow] collects.
  Future<_Answers> _join(_PriceBook book, String vsCurrency, String id) {
    var batch = book.collecting;
    if (batch == null) {
      final ids = <String>{};
      batch = book.collecting = (
        ids: ids,
        sent: Future<void>.delayed(_batchWindow)
            .then((_) => _send(book, vsCurrency, ids)),
      );
    }
    batch.ids.add(id);
    return batch.sent;
  }

  // The request completes with a Result, never an error. Each lookup runs in
  // its own error zone (RepositoryFallbackMixin wraps it in `retry`), and Dart
  // does not deliver a future's error across error zones, so a lookup that
  // joined from another zone would never complete.
  Future<_Answers> _send(_PriceBook book, String vsCurrency, Set<String> ids) {
    book.collecting = null;
    // Another request may have failed while this one was collecting.
    final failure = _coolingDown(book);
    if (failure != null) return Future.value(failure);

    book.lastLookup.removeWhere((_, at) => !_isWithin(at, _recentLookup));
    book.answers.removeWhere(
      (id, answer) =>
          !_isWithin(answer.at, _maxAge) && !book.lastLookup.containsKey(id),
    );
    final requested = {
      ...ids,
      ...book.lastLookup.keys.where((id) => !book.inFlight.containsKey(id)),
    };

    late final Future<_Answers> request;
    request =
        Result.capture(
          Future.sync(
            () => _provider.fetchCoinPrices(
              requested.toList(),
              vsCurrencies: [vsCurrency],
            ),
          ),
        ).then((result) {
          book.inFlight.removeWhere(
            (_, pending) => identical(pending, request),
          );
          final at = _clock();
          final error = result.asError;
          if (error == null) {
            final prices = result.asValue!.value;
            for (final id in requested) {
              book.answers[id] = (info: prices[id], at: at);
            }
            book.lastFailure = null;
          } else {
            book.lastFailure = (error: error, at: at);
            CoinGeckoRepository._logger.warning(
              'CoinGecko price request failed: ${error.error}',
            );
          }
          return result;
        });
    for (final id in requested) {
      book.inFlight[id] = request;
    }
    return request;
  }

  /// The error of a request that failed within [_failureCooldown], if any.
  ErrorResult? _coolingDown(_PriceBook book) {
    final failure = book.lastFailure;
    if (failure == null || !_isWithin(failure.at, _failureCooldown)) {
      return null;
    }
    return failure.error;
  }

  /// A clock that moved backwards counts as expired rather than fresh.
  bool _isWithin(DateTime at, Duration window) {
    final age = _clock().difference(at);
    return !age.isNegative && age < window;
  }
}

/// The outcome of one request: each usable price CoinGecko sent, by coin id.
typedef _Answers = Result<Map<String, AssetMarketInformation>>;

/// What is known and pending for one quote currency, keyed by coin id.
class _PriceBook {
  /// The last answer for each coin, null when CoinGecko had no usable price.
  final answers = <String, ({AssetMarketInformation? info, DateTime at})>{};

  /// When each coin was last looked up.
  final lastLookup = <String, DateTime>{};

  /// The request in flight for each coin it asks about.
  final inFlight = <String, Future<_Answers>>{};

  /// The coins waiting for the next request, and its outcome.
  ({Set<String> ids, Future<_Answers> sent})? collecting;

  ({ErrorResult error, DateTime at})? lastFailure;
}
