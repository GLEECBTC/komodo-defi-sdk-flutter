import 'package:decimal/decimal.dart';
import 'package:decimal/intl.dart';
import 'package:intl/intl.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// The symbol of the fiat currency [code], such as `€` for `EUR`, or the
/// code itself when the currency has no symbol of its own.
String fiatSymbol(String code) {
  final symbol = NumberFormat.simpleCurrency(name: code).currencySymbol;
  return symbol.isEmpty ? code : symbol;
}

/// [amount] in the fiat currency [code], such as `€100` or `€99.50`.
String formatFiatAmount(Decimal amount, String code) => DecimalFormatter(
  NumberFormat.simpleCurrency(
    name: code,
    decimalDigits: amount.isInteger ? 0 : 2,
  ),
).format(amount);

/// [amount] of a coin, to a precision that suits its size: `97.90`,
/// `1,250.5`, `0.0010234`.
String formatCryptoAmount(Decimal amount) => DecimalFormatter(
  NumberFormat(amount.abs() >= Decimal.one ? '#,##0.00##' : '0.00######'),
).format(amount);

/// How [offer] compares with the best, as a percentage without its sign,
/// such as `1.2`. Null for the best offer, or when it wasn't compared.
String? fiatPercentBelowBest(FiatOffer offer) {
  final relative = offer.relativeToBest;
  if (relative == null || relative >= Decimal.zero) return null;
  return DecimalFormatter(NumberFormat('0.0#'))
      .format(relative.abs() * Decimal.fromInt(100));
}

/// What the buyer calls [asset]: a token's symbol and network, such as
/// `USDT on TRON`, or a coin's own name.
String fiatAssetTitle(Asset asset, FiatOnrampStrings strings) {
  final parent = asset.id.parentId;
  if (parent == null) return asset.id.displayName;
  return strings.assetOnNetwork(
    asset.id.symbol.configSymbol,
    parent.subClass.formatted,
  );
}

/// What [failure] means to the buyer.
String fiatFailureMessage(
  FiatOnrampFailure? failure,
  FiatOnrampStrings strings,
) => switch (failure) {
  FiatProviderRejected(:final message) => message,
  FiatProviderUnavailable(credentialsRejected: true) =>
    strings.temporarilyUnavailable,
  _ => strings.unavailable,
};

/// What is wrong with the amount in [state], or null when nothing is.
String? fiatAmountErrorText(FiatOnrampState state, FiatOnrampStrings strings) {
  final limit = state.limit;
  final code = state.fiat?.code;
  return switch (state.amountError) {
    null => null,
    FiatAmountError.invalid => strings.amountInvalid,
    FiatAmountError.belowMinimum when limit != null && code != null =>
      strings.amountBelowMinimum(formatFiatAmount(limit.min, code)),
    FiatAmountError.aboveMaximum when limit != null && code != null =>
      strings.amountAboveMaximum(formatFiatAmount(limit.max, code)),
    _ => strings.amountInvalid,
  };
}
