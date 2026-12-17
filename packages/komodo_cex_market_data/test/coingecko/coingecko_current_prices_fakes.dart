part of 'coingecko_current_prices_test.dart';

/// When CoinGecko served the KMD and MCL entries below.
final _sampledAt = DateTime.utc(2026, 12, 17, 10, 50, 19);

final _kmdPrice = Decimal.parse('0.00398167');
final _kmdChange = Decimal.parse('-29.95855257965691');
final _btcPrice = Decimal.fromInt(86000);
final _btcPriceEur = Decimal.fromInt(73000);

/// A `/simple/price` entry last updated [updatedAgo] before [_sampledAt].
Map<String, Object?> _entry(
  double usd, {
  Duration updatedAgo = const Duration(seconds: 3),
  double? change = 1.5,
}) => {
  'usd': usd,
  'usd_24h_vol': 23.89,
  'usd_24h_change': change,
  'last_updated_at':
      _sampledAt.subtract(updatedAgo).millisecondsSinceEpoch ~/ 1000,
};

/// Serves CoinGecko's endpoints from [prices], recording every request.
class _FakeCoinGecko {
  final requests = <Uri>[];

  /// `/simple/price` entries by coin id, shaped like the live response.
  final prices = <String, Map<String, Object?>>{
    'komodo': {
      'usd': 0.00398167,
      'usd_24h_vol': 23.89,
      'usd_24h_change': -29.95855257965691,
      'last_updated_at': 1797504616,
    },
    // No longer tracked: CoinGecko still serves its last price, from May.
    'marmara-credit-loops': {
      'usd': 0.00256615,
      'usd_24h_vol': 2.97,
      'usd_24h_change': null,
      'last_updated_at': 1778624640,
    },
    'bitcoin': {..._entry(86000), 'eur': 73000, 'eur_24h_change': 1.2},
    'ethereum': _entry(3000),
  };
  int statusCode = 200;
  Completer<void>? gate;

  Iterable<Uri> get priceRequests =>
      requests.where((uri) => uri.path == '/api/v3/simple/price');

  late final client = MockClient((request) async {
    requests.add(request.url);
    await gate?.future;
    if (statusCode != 200) {
      return http.Response('{"error":"status $statusCode"}', statusCode);
    }

    final url = request.url;
    switch (url.path) {
      case '/api/v3/simple/price':
        final ids = url.queryParameters['ids']!.split(',');
        return _json({
          for (final id in ids)
            if (prices[id] case final entry?) id: entry,
        });
      case '/api/v3/coins/list':
        return _json([
          for (final id in prices.keys) {'id': id, 'symbol': id, 'name': id},
        ]);
      case '/api/v3/simple/supported_vs_currencies':
        return _json(['usd', 'eur']);
      case '/api/v3/coins/komodo/history':
        return _json({
          'id': 'komodo',
          'symbol': 'kmd',
          'name': 'Komodo',
          'market_data': {
            'current_price': {'usd': 0.0039577},
          },
        });
    }
    return http.Response('{"error":"not found"}', 404);
  });

  static http.Response _json(Object body) =>
      http.Response(jsonEncode(body), 200);
}

class _FallbackManager with RepositoryFallbackMixin {
  _FallbackManager(this.priceRepositories);

  @override
  final List<CexRepository> priceRepositories;

  @override
  final RepositorySelectionStrategy selectionStrategy =
      DefaultRepositorySelectionStrategy();
}

AssetId _asset(String coinGeckoId) => AssetId(
  id: coinGeckoId,
  name: coinGeckoId,
  symbol: AssetSymbol(
    assetConfigId: coinGeckoId.toUpperCase(),
    coinGeckoId: coinGeckoId,
  ),
  chainId: AssetChainId(chainId: 0),
  derivationPath: null,
  subClass: CoinSubClass.utxo,
);

Future<List<Object>> _outcomes(List<Future<Object>> lookups) => Future.wait([
  for (final lookup in lookups)
    lookup.then<Object>((value) => value, onError: (Object e) => e),
]).timeout(const Duration(seconds: 5));
