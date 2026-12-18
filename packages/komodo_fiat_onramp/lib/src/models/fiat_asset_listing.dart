import 'package:equatable/equatable.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

/// A coin a provider sells, described by identifiers that any wallet asset
/// can be matched against.
///
/// Providers name chains and coins in their own ways. Matching on standard
/// identifiers keeps each provider's catalogue in step with the wallet's
/// assets without a table per provider: an EVM chain id with a contract
/// address picks out a token, the chain id alone picks out the chain's native
/// coin, and a contract or mint address, or for a native coin its CoinGecko
/// id, picks out a coin on any other chain.
class FiatAssetListing extends Equatable {
  /// Creates a listing. [code] and [network] are the provider's own names,
  /// which its requests use.
  const FiatAssetListing({
    required this.code,
    required this.network,
    this.evmChainId,
    this.contractAddress,
    this.coinGeckoId,
  });

  /// The provider's code for the coin, such as `USDT`.
  final String code;

  /// The provider's name for the network, such as `tron`.
  final String network;

  /// The chain id, when the provider names one for an EVM chain.
  final int? evmChainId;

  /// The token's contract or mint address. Null, empty or the zero address
  /// for a chain's native coin.
  final String? contractAddress;

  /// The coin's CoinGecko id, such as `bitcoin`.
  final String? coinGeckoId;

  static final _zeroAddress = RegExp(r'^0x0{40}$');
  static final _evmAddress = RegExp(r'^0x[0-9a-fA-F]{40}$');

  /// The token address, or null for a native coin.
  String? get tokenAddress => switch (contractAddress?.trim()) {
    final String address
        when address.isNotEmpty && !_zeroAddress.hasMatch(address) =>
      address,
    _ => null,
  };

  /// Whether [asset] is this coin on this chain, so that buying the listing
  /// delivers to the asset's address.
  ///
  /// It never guesses a chain. An EVM asset matches only a listing that names
  /// its chain id, because the same coin, and often the same contract
  /// address, exists on many EVM chains. A testnet asset never matches.
  bool matches(Asset asset) {
    if (asset.protocol.isTestnet) return false;
    final chainId = evmChainId;
    if (asset.protocol is Erc20Protocol) {
      if (chainId == null || chainId != _evmChainIdOf(asset)) return false;
    } else if (chainId != null) {
      return false;
    }

    final token = tokenAddress;
    if (token != null) {
      // Without a chain id, an EVM-format address could be on any EVM chain.
      if (chainId == null && _evmAddress.hasMatch(token)) return false;
      final assetToken = asset.protocol.contractAddress;
      return assetToken != null && _sameAddress(token, assetToken);
    }
    if (_isToken(asset)) return false;
    // An EVM chain has one native coin, so its chain id names it.
    if (chainId != null) return true;
    final coin = coinGeckoId;
    return coin != null && coin == asset.id.symbol.coinGeckoId;
  }

  /// Whether [asset] lives on another coin's chain. An asset read without
  /// the asset registry has no parent id, so its config decides as well.
  static bool _isToken(Asset asset) =>
      asset.id.isChildAsset ||
      asset.protocol.contractAddress != null ||
      asset.protocol.config['parent_coin'] is String;

  static int? _evmChainIdOf(Asset asset) => switch (asset.id.chainId) {
    final AssetChainId chain => chain.chainId,
    _ => null,
  };

  /// Hex addresses compare without case, which only carries a checksum.
  /// Every other address format here is case-sensitive.
  static bool _sameAddress(String a, String b) =>
      a.startsWith('0x') && b.startsWith('0x')
      ? a.toLowerCase() == b.toLowerCase()
      : a == b;

  @override
  List<Object?> get props => [
    code,
    network,
    evmChainId,
    contractAddress,
    coinGeckoId,
  ];
}

/// Finding a wallet asset in a provider's catalogue.
extension FiatAssetListings on Iterable<FiatAssetListing> {
  /// The one listing that is [asset], or null when none is, or when more than
  /// one is and buying could deliver on either.
  FiatAssetListing? listingFor(Asset asset) {
    FiatAssetListing? found;
    for (final listing in this) {
      if (!listing.matches(asset)) continue;
      if (found != null && found != listing) return null;
      found = listing;
    }
    return found;
  }

  /// Each of [assets] that one listing is, with that listing.
  ///
  /// It refuses what [listingFor] refuses, and one more thing that only the
  /// whole set shows: a listing that assets of different kinds are, such as a
  /// coin's own chain and a twin of it on another chain with the same
  /// CoinGecko id, is none of them, because the id alone can't say which
  /// chain the provider delivers on.
  Map<AssetId, FiatAssetListing> listingsFor(Iterable<Asset> assets) {
    final listings = <AssetId, FiatAssetListing>{};
    final kinds = <FiatAssetListing, Set<CoinSubClass>>{};
    for (final asset in assets) {
      final listing = listingFor(asset);
      if (listing == null) continue;
      listings[asset.id] = listing;
      (kinds[listing] ??= {}).add(asset.protocol.subClass);
    }
    return listings..removeWhere((_, listing) => kinds[listing]!.length > 1);
  }
}
