import 'package:flutter/material.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// The button that opens [providerName]'s checkout, with a spinner while
/// the order is opened.
class FiatContinueButton extends StatelessWidget {
  /// Creates the button. It is disabled while [onPressed] is null.
  const FiatContinueButton({
    required this.onPressed,
    this.providerName,
    this.isSubmitting = false,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// Called to continue to the provider.
  final VoidCallback? onPressed;

  /// The provider the buyer continues with, once one has priced the
  /// purchase.
  final String? providerName;

  /// Whether the order is being opened.
  final bool isSubmitting;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final provider = providerName;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton(
        onPressed: isSubmitting ? null : onPressed,
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.titleMedium,
        ),
        child: isSubmitting
            ? const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      provider == null
                          ? strings.continueLabel
                          : strings.continueWith(provider),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (provider != null) ...[
                    const SizedBox(width: 10),
                    const Icon(Icons.open_in_new, size: 20),
                  ],
                ],
              ),
      ),
    );
  }
}
