import 'package:flutter/material.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_ui/src/defi/asset/asset_logo.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_format.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// The asset being bought, with its network, and that it goes straight to
/// this wallet. Tapping it changes the asset when [onPressed] is set.
class FiatAssetCard extends StatelessWidget {
  /// Creates the card for [asset].
  const FiatAssetCard({
    required this.asset,
    this.onPressed,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// The asset being bought.
  final Asset asset;

  /// Called to change the asset.
  final VoidCallback? onPressed;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FiatOnrampCard(
      onPressed: onPressed,
      child: Row(
        children: [
          AssetLogo(asset, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fiatAssetTitle(asset, strings),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  strings.deliveredToWallet,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onPressed != null)
            Icon(Icons.expand_more, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
