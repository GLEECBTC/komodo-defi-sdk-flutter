import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_responses.dart';
import 'package:test/test.dart';

import '../fixtures.dart';

String _name(FiatAssetListing listing) => '${listing.code}@${listing.network}';

void main() {
  final listings = transakListingsIn(transakCryptoCurrenciesReply);

  FiatAssetListing listing(String name) =>
      listings.singleWhere((listing) => _name(listing) == name);

  for (final (label, assets) in [
    ('with known ids', registryAssets),
    ('without known ids', standaloneAssets),
  ]) {
    group('Transak fixture listings for assets built $label', () {
      test('every fixture config but SEPOLIAETH builds an asset', () {
        expect(assets.skipped, unbuildableTickers);
        expect(
          assets.byTicker.keys,
          unorderedEquals(
            transakListingByTicker.keys.toSet().difference(unbuildableTickers),
          ),
        );
      });

      for (final MapEntry(key: ticker, value: expected)
          in transakListingByTicker.entries) {
        if (unbuildableTickers.contains(ticker)) continue;
        test('$ticker is ${expected ?? 'no listing'}', () {
          final asset = assets[ticker];
          final matching = [
            for (final listing in listings)
              if (listing.matches(asset)) _name(listing),
          ];

          expect(matching, expected == null ? isEmpty : [expected]);
          final found = listings.listingFor(asset);
          expect(found == null ? null : _name(found), expected);
        });
      }

      test('ETH is not ETH on MegaETH, Fuel or Arbitrum', () {
        for (final name in ['ETH@megaeth', 'ETH@fuel', 'ETH@arbitrum']) {
          expect(listing(name).matches(assets['ETH']), isFalse, reason: name);
        }
      });

      test('USDT-ERC20 is never ETH on Ethereum', () {
        expect(listing('ETH@ethereum').matches(assets['USDT-ERC20']), isFalse);
      });
    });
  }

  test('suspended and disallowed coins are not listed', () {
    final codes = listings.map((listing) => listing.code);

    expect(codes, isNot(contains('SUSP')));
    expect(codes, isNot(contains('NOPE')));
  });

  group('tokenAddress', () {
    FiatAssetListing withAddress(String? address) => FiatAssetListing(
      code: 'USDT',
      network: 'ethereum',
      evmChainId: 1,
      contractAddress: address,
    );

    test('is null for a native coin', () {
      for (final address in [
        null,
        '',
        '   ',
        '0x0000000000000000000000000000000000000000',
      ]) {
        expect(withAddress(address).tokenAddress, isNull, reason: address);
      }
    });

    test('is the trimmed address of a token', () {
      expect(
        withAddress(' 0xdac17f958d2ee523a2206206994597c13d831ec7 ')
            .tokenAddress,
        '0xdac17f958d2ee523a2206206994597c13d831ec7',
      );
    });
  });

  group('matches', () {
    final usdtErc20 = registryAssets['USDT-ERC20'];
    final usdtAddress = usdtErc20.protocol.contractAddress!;

    test('an EVM token address in any letter case', () {
      for (final address in [
        usdtAddress,
        usdtAddress.toLowerCase(),
        '0x${usdtAddress.substring(2).toUpperCase()}',
      ]) {
        final listing = FiatAssetListing(
          code: 'USDT',
          network: 'ethereum',
          evmChainId: 1,
          contractAddress: address,
        );
        expect(listing.matches(usdtErc20), isTrue, reason: address);
      }
    });

    test('no TRON address in another letter case', () {
      final usdtTrc20 = registryAssets['USDT-TRC20'];
      final address = usdtTrc20.protocol.contractAddress!;

      for (final changed in [address.toLowerCase(), address.toUpperCase()]) {
        final listing = FiatAssetListing(
          code: 'USDT',
          network: 'tron',
          contractAddress: changed,
        );
        expect(listing.matches(usdtTrc20), isFalse, reason: changed);
      }
    });

    test('nothing for a chainless token listing at an EVM address, not even '
        'a QRC-20 at that address', () {
      final crt = registryAssets['CRT-QRC20'];
      for (final asset in [crt, usdtErc20]) {
        final listing = FiatAssetListing(
          code: 'TOKEN',
          network: 'somechain',
          contractAddress: asset.protocol.contractAddress,
        );

        for (final candidate in registryAssets.byTicker.values) {
          expect(listing.matches(candidate), isFalse, reason: '$candidate');
        }
      }
    });

    test('no testnet asset', () {
      final testnetEth = Asset.fromJson({
        ...coinConfigs['ETH']!,
        'is_testnet': true,
      });

      expect(testnetEth.protocol.isTestnet, isTrue);
      expect(listing('ETH@ethereum').matches(testnetEth), isFalse);
    });
  });

  group('listingFor', () {
    final btc = registryAssets['BTC'];
    const onMainnet = FiatAssetListing(
      code: 'BTC',
      network: 'mainnet',
      coinGeckoId: 'bitcoin',
    );

    test('is null when two different listings are the asset', () {
      const onLightning = FiatAssetListing(
        code: 'BTC',
        network: 'lightning',
        coinGeckoId: 'bitcoin',
      );

      expect([onMainnet, onLightning].listingFor(btc), isNull);
    });

    test('is the listing when the listings that are the asset are '
        'equal', () {
      const again = FiatAssetListing(
        code: 'BTC',
        network: 'mainnet',
        coinGeckoId: 'bitcoin',
      );

      expect([onMainnet, again].listingFor(btc), onMainnet);
    });

    test('is null when no listing is the asset', () {
      expect(const <FiatAssetListing>[].listingFor(btc), isNull);
      expect([onMainnet].listingFor(registryAssets['SOL']), isNull);
    });
  });

  group('listingsFor', () {
    const pirate = FiatAssetListing(
      code: 'ARRR',
      network: 'mainnet',
      coinGeckoId: 'pirate-chain',
    );
    final arrr = registryAssets['ARRR'];
    final vArrr = registryAssets['vARRR'];

    test('gives each asset the one listing it is', () {
      const onMainnet = FiatAssetListing(
        code: 'BTC',
        network: 'mainnet',
        coinGeckoId: 'bitcoin',
      );
      final btc = registryAssets['BTC'];
      final segwit = registryAssets['BTC-segwit'];

      expect([onMainnet].listingsFor([btc, segwit, registryAssets['SOL']]), {
        btc.id: onMainnet,
        segwit.id: onMainnet,
      });
    });

    test('drops a listing that assets on different chains are', () {
      expect(arrr.protocol.subClass, isNot(vArrr.protocol.subClass));
      expect([pirate].listingFor(arrr), pirate);
      expect([pirate].listingFor(vArrr), pirate);

      expect([pirate].listingsFor([arrr, vArrr]), isEmpty);
    });

    test('keeps the listing for the one asset given', () {
      expect([pirate].listingsFor([arrr]), {arrr.id: pirate});
    });
  });
}
