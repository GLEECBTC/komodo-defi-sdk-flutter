import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';

// Shared fixtures. The JSON files under test/fixtures/ hold real data: coins
// configs from the coins repository and Transak's live crypto catalogue.

/// Real coins configs, keyed by ticker.
final Map<String, Map<String, dynamic>> coinConfigs = {
  for (final MapEntry(:key, :value) in _readJson(
    'test/fixtures/coins_config_subset.json',
  ).entries)
    key: value as Map<String, dynamic>,
};

/// Transak's crypto-currencies reply as the proxy relays it: a subset of the
/// live catalogue, plus a suspended `SUSP` entry and a disallowed `NOPE`.
final Map<String, dynamic> transakCryptoCurrenciesReply = _readJson(
  'test/fixtures/transak_crypto_currencies.json',
);

/// The fixture assets, keyed by ticker, built as the SDK's asset registry
/// builds them: every config's id first, then each asset with those ids, so
/// that a token knows its parent.
final AssetSet registryAssets = AssetSet._build(withKnownIds: true);

/// The fixture assets built without known ids, as a cache or a transaction
/// record restores them: no token knows its parent.
final AssetSet standaloneAssets = AssetSet._build(withKnownIds: false);

/// The Transak listing, as `<code>@<network>`, each fixture asset is, or null
/// for an asset that no listing is.
const Map<String, String?> transakListingByTicker = {
  'ETH': 'ETH@ethereum',
  'ETH-ARB20': 'ETH@arbitrum',
  'USDT-ERC20': 'USDT@ethereum',
  'BTC': 'BTC@mainnet',
  'BTC-segwit': 'BTC@mainnet',
  'USDT-TRC20': 'USDT@tron',
  'SOL': 'SOL@solana',
  'USDC-SOL': 'USDC@solana',
  'ATOM': 'ATOM@mainnet',
  'POL': 'POL@polygon',
  'ETH-PLG20': 'WETH@polygon',
  // The config's coingecko_id is empty.
  'TRX': null,
  // Transak gives no chain id for Ethereum Classic.
  'ETC': null,
  // Its address is USDC@apechain's, which has no chain id.
  'XAUT-PLG20': null,
  'NFT_ETH': null,
  'ATOM-IBC_IRIS': null,
  'IRIS': null,
  'CRT-QRC20': null,
  'QTUM': null,
  'SEPOLIAETH': null,
  // Pirate Chain's own coin and its twin on Verus share a CoinGecko id, and
  // Transak's fixture catalogue lists neither.
  'ARRR': null,
  'vARRR': null,
};

/// Configs that build no asset. SEPOLIAETH's config has no nodes and no swap
/// contracts, so `Erc20Protocol` refuses it and the asset registry skips it;
/// it never reaches the on-ramp. Its config also says it is not a testnet.
const Set<String> unbuildableTickers = {'SEPOLIAETH'};

/// Assets built from [coinConfigs], with the tickers that failed to build.
class AssetSet {
  AssetSet._(this.byTicker, this.skipped);

  /// Builds the assets, without the stack trace komodo_defi_types prints for
  /// each config it refuses: [skipped] names those.
  factory AssetSet._build({required bool withKnownIds}) => runZoned(
    () => AssetSet._buildLoudly(withKnownIds: withKnownIds),
    zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
  );

  factory AssetSet._buildLoudly({required bool withKnownIds}) {
    final skipped = <String>{};
    T? attempt<T>(String ticker, T Function() build) {
      try {
        return build();
        // The registry skips a config that throws anything, as this does.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        skipped.add(ticker);
        return null;
      }
    }

    final knownIds = withKnownIds
        ? {
            for (final MapEntry(key: ticker, value: config)
                in coinConfigs.entries)
              ?attempt(ticker, () => AssetId.parse(config, knownIds: null)),
          }
        : null;
    final byTicker = {
      for (final MapEntry(key: ticker, value: config) in coinConfigs.entries)
        if (attempt(
              ticker,
              () => Asset.fromJson(config, knownIds: knownIds),
            )
            case final asset?)
          ticker: asset,
    };
    return AssetSet._(byTicker, skipped);
  }

  /// The assets by ticker, in the configs' order.
  final Map<String, Asset> byTicker;

  /// The tickers whose config failed to build.
  final Set<String> skipped;

  /// The asset for [ticker].
  Asset operator [](String ticker) =>
      byTicker[ticker] ?? (throw ArgumentError.value(ticker, 'ticker'));
}

/// The US dollar.
const usd = FiatCurrency(code: 'USD', name: 'US Dollar');

/// The euro.
const eur = FiatCurrency(code: 'EUR', name: 'Euro');

/// The pound sterling.
const gbp = FiatCurrency(code: 'GBP', name: 'British Pound');

/// [value] as a decimal.
Decimal dec(String value) => Decimal.parse(value);

/// A payment method of the provider [providerId], named [providerName].
FiatPaymentMethod paymentMethod(
  String id, {
  String providerId = 'transak',
  String providerName = 'Transak',
  FiatLimit? limit,
}) => FiatPaymentMethod(
  providerId: providerId,
  providerName: providerName,
  id: id,
  name: id,
  limit: limit,
);

/// A quote of [crypto] of [asset] for [fiatAmount] of [fiat] paid with
/// [method].
FiatQuote quoteOf(
  FiatPaymentMethod method, {
  required Asset asset,
  required String fiatAmount,
  required String crypto,
  FiatCurrency fiat = eur,
}) => FiatQuote(
  method: method,
  fiat: fiat,
  asset: asset,
  fiatAmount: dec(fiatAmount),
  cryptoAmount: dec(crypto),
);

/// The wallet's receive [addresses] for [asset].
AssetPubkeys pubkeysOf(Asset asset, List<String> addresses) => AssetPubkeys(
  assetId: asset.id,
  keys: [
    for (final address in addresses)
      PubkeyInfo(
        address: address,
        derivationPath: null,
        chain: null,
        balance: BalanceInfo.zero(),
        coinTicker: asset.id.id,
      ),
  ],
  availableAddressesCount: addresses.length,
  syncStatus: SyncStatusEnum.success,
);

Map<String, dynamic> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
