import 'package:decimal/decimal.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';

// The proxy contract's quote amount: 9 whole digits and 2 decimals at most.
final _fiatAmount = RegExp(r'^\d{1,9}([.,]\d{0,2})?$');

/// [text] as a fiat amount, or null when it isn't one.
///
/// Takes up to 9 whole digits with at most one decimal separator, either `.`
/// or `,`, and up to 2 decimals, as typed into an amount field. Grouping
/// separators, signs and exponents are not amounts. Two decimals keep the
/// amount exact as the number a checkout session sends, and leave a provider
/// nothing to round.
Decimal? parseFiatAmount(String text) {
  final trimmed = text.trim();
  if (!_fiatAmount.hasMatch(trimmed)) return null;
  final normalized = trimmed.replaceAll(',', '.');
  return Decimal.tryParse(
    normalized.endsWith('.')
        ? normalized.substring(0, normalized.length - 1)
        : normalized,
  );
}

/// What is wrong with an amount the buyer typed.
enum FiatAmountError {
  /// The text is not an amount.
  invalid,

  /// The amount is below the payment method's minimum.
  belowMinimum,

  /// The amount is above the payment method's maximum.
  aboveMaximum;

  /// The error for [text] under [limit], or null when the amount is usable or
  /// nothing is typed yet.
  static FiatAmountError? of(String text, FiatLimit? limit) {
    if (text.trim().isEmpty) return null;
    final amount = parseFiatAmount(text);
    if (amount == null || amount <= Decimal.zero) return invalid;
    if (limit == null) return null;
    if (amount < limit.min) return belowMinimum;
    if (amount > limit.max) return aboveMaximum;
    return null;
  }
}
