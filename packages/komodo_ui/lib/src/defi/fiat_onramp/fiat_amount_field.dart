import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_format.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// The amount to pay, large and centred, after its currency's symbol, with
/// a button to change the currency.
class FiatAmountField extends StatefulWidget {
  /// Creates the input showing [text].
  const FiatAmountField({
    required this.text,
    required this.onChanged,
    this.currency,
    this.onCurrencyPressed,
    this.errorText,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// The amount as typed.
  final String text;

  /// Called with the text as the buyer types.
  final ValueChanged<String> onChanged;

  /// The currency the amount is in.
  final FiatCurrency? currency;

  /// Called when the buyer asks to change the currency. Without it, the
  /// currency can't be changed.
  final VoidCallback? onCurrencyPressed;

  /// What is wrong with the amount, shown under it.
  final String? errorText;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  State<FiatAmountField> createState() => _FiatAmountFieldState();
}

class _FiatAmountFieldState extends State<FiatAmountField> {
  late final _controller = TextEditingController(text: widget.text);

  // Digits and decimal separators, at most 12: 9 whole digits, a separator
  // and 2 decimals. Anything else that gets through is reported by the bloc.
  static final _formatters = [
    FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
    LengthLimitingTextInputFormatter(12),
  ];

  @override
  void didUpdateWidget(FiatAmountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.text,
        selection: TextSelection.collapsed(offset: widget.text.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.displayMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface,
    );
    final currency = widget.currency;
    final errorText = widget.errorText;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (currency != null)
          _CurrencyButton(
            code: currency.code,
            tooltip: widget.strings.changeCurrency,
            onPressed: widget.onCurrencyPressed,
          ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (currency != null)
                Text(fiatSymbol(currency.code), style: style),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 32),
                child: IntrinsicWidth(
                  child: Semantics(
                    label: widget.strings.amountLabel,
                    child: TextField(
                      controller: _controller,
                      onChanged: widget.onChanged,
                      style: style,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: _formatters,
                      decoration: InputDecoration.collapsed(
                        hintText: '0',
                        hintStyle: style?.copyWith(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              errorText,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _CurrencyButton extends StatelessWidget {
  const _CurrencyButton({
    required this.code,
    required this.tooltip,
    this.onPressed,
  });

  final String code;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final label = Text(code);
    if (onPressed == null) {
      return Padding(padding: const EdgeInsets.all(8), child: label);
    }
    return Tooltip(
      message: tooltip,
      child: TextButton.icon(
        onPressed: onPressed,
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.expand_more),
        label: label,
      ),
    );
  }
}
