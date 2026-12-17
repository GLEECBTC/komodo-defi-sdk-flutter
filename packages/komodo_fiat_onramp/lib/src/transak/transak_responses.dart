import 'package:decimal/decimal.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_asset_listing.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_onramp_failure.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_onramp_proxy_client.dart';

// Parsers for the Transak replies the on-ramp proxy relays. Each one throws a
// FormatException for a reply it can't use, and skips a catalogue entry it
// can't read rather than failing the whole catalogue.

/// The provider id Transak's failures carry.
const transakProviderId = 'transak';

final _fiatCode = RegExp(r'^[A-Z]{3}$');
final _partnerRefusal = RegExp(
  'partnerApiKey|partner account',
  caseSensitive: false,
);
const _maxMessageLength = 300;

/// Transak's refusal in [reply], relayed with HTTP [httpStatus], or null when
/// it refuses nothing.
///
/// Transak nests its error, `{"error": {"statusCode": 400, "message": ...}}`,
/// or puts it at the top level. A 400 about the partner key or account
/// refuses the proxy's credentials, not the buyer. The proxy's own refusals,
/// `{"error": "<sentence>"}`, are not Transak's and return null.
FiatOnrampFailure? transakRefusalIn(int httpStatus, JsonMap reply) {
  final error = reply['error'];
  final source = error is JsonMap ? error : reply;
  final status = fiatStatusCode(source['statusCode']);
  if (status == null || status < 400 || status >= 500) return null;
  final message = switch (source['message']) {
    final String text => text.trim(),
    final List<dynamic> lines => lines.whereType<String>().join('; ').trim(),
    _ => '',
  };
  if (_partnerRefusal.hasMatch(message)) {
    return FiatProviderUnavailable(
      providerId: transakProviderId,
      statusCode: httpStatus,
      credentialsRejected: true,
      providerCode: safeProviderCode(status) ?? '400',
    );
  }
  if (message.isEmpty) {
    return FiatProviderUnavailable(
      providerId: transakProviderId,
      statusCode: httpStatus,
    );
  }
  return FiatProviderRejected(
    providerId: transakProviderId,
    statusCode: status,
    message: message.length <= _maxMessageLength
        ? message
        : '${message.substring(0, _maxMessageLength)}…',
  );
}

/// A fiat currency Transak accepts, with its active payment options.
class TransakFiat {
  /// Creates a currency entry.
  const TransakFiat({
    required this.symbol,
    required this.name,
    required this.paymentOptions,
  });

  /// The currencies in a fiat-currencies [reply] that Transak allows and that
  /// have at least one active payment option.
  static List<TransakFiat> listFrom(JsonMap reply) {
    final entries = reply['response'];
    if (entries is! List) throw const FormatException('No fiat list');
    return [
      for (final entry in entries)
        if (entry
            case {
              'symbol': final String symbol,
              'name': final String name,
              'isAllowed': true,
              'paymentOptions': final List<dynamic> options,
            }
            when _fiatCode.hasMatch(symbol))
          if (TransakPaymentOption.activeIn(options) case final active
              when active.isNotEmpty)
            TransakFiat(symbol: symbol, name: name, paymentOptions: active),
    ];
  }

  /// The ISO 4217 code.
  final String symbol;

  /// Transak's name for the currency.
  final String name;

  /// The ways to pay in the currency.
  final List<TransakPaymentOption> paymentOptions;
}

/// A way to pay in a fiat currency, with the limits Transak states for it.
class TransakPaymentOption {
  /// Creates a payment option.
  const TransakPaymentOption({
    required this.id,
    required this.name,
    this.limitCurrency,
    this.minAmount,
    this.maxAmount,
  });

  /// The active options in a currency's [options].
  static List<TransakPaymentOption> activeIn(List<dynamic> options) => [
    for (final option in options)
      if (option
          case {
            'id': final String id,
            'name': final String name,
            'isActive': true,
          }
          when id.isNotEmpty && name.isNotEmpty)
        TransakPaymentOption(
          id: id,
          name: name,
          limitCurrency: switch (option['limitCurrency']) {
            final String code => code,
            _ => null,
          },
          minAmount: transakDecimal(option['minAmount']),
          maxAmount: transakDecimal(option['maxAmount']),
        ),
  ];

  /// Transak's id for the option, such as `credit_debit_card`.
  final String id;

  /// Transak's name for the option.
  final String name;

  /// The currency [minAmount] and [maxAmount] are in, which is often not the
  /// currency the option belongs to.
  final String? limitCurrency;

  /// The smallest amount, in [limitCurrency].
  final Decimal? minAmount;

  /// The largest amount, in [limitCurrency].
  final Decimal? maxAmount;

  /// The option's limits, when Transak states them in [fiat] itself.
  FiatLimit? limitIn(String fiat) {
    final min = minAmount;
    final max = maxAmount;
    if (limitCurrency != fiat || min == null || max == null || min > max) {
      return null;
    }
    return FiatLimit(min: min, max: max);
  }
}

/// The coins in a crypto-currencies [reply] that Transak allows and has not
/// suspended, described by their standard identifiers.
///
/// Transak gives each coin its CoinGecko id as `coinId`, a token its
/// contract or mint address as `address`, and an EVM network its chain id.
List<FiatAssetListing> transakListingsIn(JsonMap reply) {
  final entries = reply['response'];
  if (entries is! List) throw const FormatException('No crypto list');
  return [
    for (final entry in entries)
      if (entry
          case {
            'symbol': final String symbol,
            'isAllowed': true,
            'network': {'name': final String network} && final JsonMap chain,
          }
          when entry['isSuspended'] != true && symbol.isNotEmpty)
        FiatAssetListing(
          code: symbol,
          network: network,
          evmChainId: switch (chain['chainId']) {
            final int id => id,
            final String id => int.tryParse(id),
            _ => null,
          },
          contractAddress: switch (entry['address']) {
            final String address => address,
            _ => null,
          },
          coinGeckoId: switch (entry['coinId']) {
            final String id when id.isNotEmpty => id,
            _ => null,
          },
        ),
  ];
}

/// Transak's price for buying with one payment option.
class TransakQuote {
  /// Creates a quote.
  const TransakQuote({
    required this.fiatCurrency,
    required this.cryptoCurrency,
    required this.network,
    required this.fiatAmount,
    required this.cryptoAmount,
    this.paymentMethod,
  });

  /// The quote in a quotes [reply].
  factory TransakQuote.fromReply(JsonMap reply) {
    if (reply case {
      'response':
          {
            'fiatCurrency': final String fiatCurrency,
            'cryptoCurrency': final String cryptoCurrency,
            'network': final String network,
            'fiatAmount': final Object fiatAmount,
            'cryptoAmount': final Object cryptoAmount,
          } &&
          final JsonMap response,
    }) {
      final fiat = transakDecimal(fiatAmount);
      final crypto = transakDecimal(cryptoAmount);
      if (fiat != null && crypto != null && crypto > Decimal.zero) {
        return TransakQuote(
          fiatCurrency: fiatCurrency,
          cryptoCurrency: cryptoCurrency,
          network: network,
          paymentMethod: switch (response['paymentMethod']) {
            final String method => method,
            _ => null,
          },
          fiatAmount: fiat,
          cryptoAmount: crypto,
        );
      }
    }
    throw const FormatException('Not a Transak quote');
  }

  /// The currency paid.
  final String fiatCurrency;

  /// The coin bought.
  final String cryptoCurrency;

  /// The network the coin is delivered on.
  final String network;

  /// The payment option priced, when the reply names it.
  final String? paymentMethod;

  /// The amount paid.
  final Decimal fiatAmount;

  /// The amount received, after fees.
  final Decimal cryptoAmount;
}

/// The widget URL in a session [reply].
Uri transakWidgetUrlIn(JsonMap reply) {
  if (reply case {'data': {'widgetUrl': final String url}}) {
    final parsed = Uri.tryParse(url);
    if (parsed != null) return parsed;
  }
  throw const FormatException('No widget URL');
}

/// [value] as a decimal, or null when it isn't a finite number.
Decimal? transakDecimal(Object? value) => switch (value) {
  final num number when number.isFinite => Decimal.parse(number.toString()),
  final String text => Decimal.tryParse(text),
  _ => null,
};
