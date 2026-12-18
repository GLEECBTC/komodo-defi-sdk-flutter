import 'package:flutter/material.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// Why something on the on-ramp failed, with a way to try again.
class FiatOnrampFailureView extends StatelessWidget {
  /// Creates the view showing [message].
  const FiatOnrampFailureView({
    required this.message,
    this.onRetry,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// What failed, for the buyer.
  final String message;

  /// Called to try again. Without it, there is no retry button.
  final VoidCallback? onRetry;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final retry = onRetry;
    return FiatOnrampCard(
      child: Row(
        children: [
          Icon(Icons.error_outline, color: theme.colorScheme.error),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
          if (retry != null) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: retry, child: Text(strings.retry)),
          ],
        ],
      ),
    );
  }
}
