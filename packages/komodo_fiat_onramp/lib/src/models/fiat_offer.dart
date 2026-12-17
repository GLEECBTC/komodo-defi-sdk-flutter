import 'package:decimal/decimal.dart';
import 'package:equatable/equatable.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_currency.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';

/// What a provider would deliver for an amount of fiat paid one way, fees
/// included.
///
/// A quote names everything it prices, so an order opened from it buys
/// exactly what the buyer was shown.
class FiatQuote extends Equatable {
  /// Creates a quote of [cryptoAmount] of [asset] for [fiatAmount] of [fiat]
  /// paid with [method].
  const FiatQuote({
    required this.method,
    required this.fiat,
    required this.asset,
    required this.fiatAmount,
    required this.cryptoAmount,
  });

  /// The way to pay, which also names the provider.
  final FiatPaymentMethod method;

  /// The currency paid.
  final FiatCurrency fiat;

  /// The asset bought.
  final Asset asset;

  /// The amount of [fiat] paid.
  final Decimal fiatAmount;

  /// The amount of [asset] the buyer receives, after the provider's fees.
  final Decimal cryptoAmount;

  /// Whether this quote prices [amount] of [fiat] in [asset].
  bool prices({
    required FiatCurrency fiat,
    required AssetId asset,
    required Decimal amount,
  }) => this.fiat == fiat && this.asset.id == asset && fiatAmount == amount;

  @override
  List<Object?> get props => [method, fiat, asset.id, fiatAmount, cryptoAmount];
}

/// A quote, ranked among the others for the same purchase.
class FiatOffer extends Equatable {
  /// Creates an offer at [quote].
  const FiatOffer({
    required this.quote,
    this.relativeToBest,
    this.isEstimate = false,
  });

  /// What the buyer pays and receives.
  final FiatQuote quote;

  /// How the offer compares with the best one among those listed with it,
  /// as a fraction of the best offer's crypto amount: zero for the best,
  /// `-0.02` for an offer that delivers 2% less. Null when not compared.
  final Decimal? relativeToBest;

  /// Whether [quote] is worked out from an earlier quote for another amount
  /// rather than quoted by the provider. An estimate can't be bought.
  final bool isEstimate;

  /// The way to pay.
  FiatPaymentMethod get method => quote.method;

  /// Whether this is the best offer among those listed with it.
  bool get isBest => relativeToBest == Decimal.zero;

  /// This offer with [relativeToBest] set.
  FiatOffer comparedAt(Decimal? relativeToBest) => FiatOffer(
    quote: quote,
    relativeToBest: relativeToBest,
    isEstimate: isEstimate,
  );

  @override
  List<Object?> get props => [quote, relativeToBest, isEstimate];
}
