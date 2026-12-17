import 'package:flutter/material.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// That the purchase finishes with [provider], a separate company that
/// checks the buyer's identity and handles their payment details.
class FiatPartnerNotice extends StatelessWidget {
  /// Creates the notice for [provider].
  const FiatPartnerNotice({
    required this.provider,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// The provider's name.
  final String provider;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return FiatOnrampCard(
      color: theme.colorScheme.surfaceContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              strings.partnerNotice(provider),
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
