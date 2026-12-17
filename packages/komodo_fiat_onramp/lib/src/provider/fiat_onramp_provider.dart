import 'package:decimal/decimal.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_currency.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_offer.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';

/// An on-ramp provider that sells crypto for fiat.
///
/// Each call throws a `FiatOnrampFailure` when the provider gives no usable
/// answer: `FiatProviderRejected` when it refuses the request for a reason the
/// buyer should see, `FiatProviderUnavailable` otherwise. The repository
/// treats any other error as the provider being unavailable.
///
/// A provider matches its catalogue to the wallet's assets by standard
/// identifiers; `FiatAssetListing` does that for any provider.
abstract interface class FiatOnrampProvider {
  /// A stable id, such as `transak`.
  String get id;

  /// The provider's name, shown to the buyer.
  String get name;

  /// The currencies the provider accepts.
  Future<List<FiatCurrency>> fiatCurrencies();

  /// Which of [walletAssets] the provider sells and can deliver to, in their
  /// given order.
  ///
  /// Pass every asset the wallet knows, not only those it has activated: an
  /// asset is sold only when the set shows which chain the provider's
  /// listing is on.
  Future<List<Asset>> purchasableAssets(Iterable<Asset> walletAssets);

  /// The ways to pay in [fiat] for [asset].
  Future<List<FiatPaymentMethod>> paymentMethods({
    required FiatCurrency fiat,
    required Asset asset,
  });

  /// What [amount] of [fiat] buys of [asset] when paid with [method]. The
  /// quote names all four, as asked.
  Future<FiatQuote> quote({
    required FiatPaymentMethod method,
    required FiatCurrency fiat,
    required Asset asset,
    required Decimal amount,
  });

  /// Opens an order for exactly what [quote] prices, delivered to [address],
  /// and returns its checkout page.
  Future<FiatCheckout> createCheckout({
    required FiatQuote quote,
    required String address,
  });

  /// The order's statuses until it ends. The stream ends without an error
  /// when the provider stops reporting, because that says nothing about the
  /// payment.
  Stream<FiatOrderStatus> watchOrder(FiatCheckout checkout);
}
