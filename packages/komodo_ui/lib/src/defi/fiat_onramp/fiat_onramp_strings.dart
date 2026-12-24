/// Every text the on-ramp widgets show, in English.
///
/// A host with its own translations extends this class and overrides what it
/// translates:
///
/// ```dart
/// class MyFiatOnrampStrings extends FiatOnrampStrings {
///   const MyFiatOnrampStrings();
///
///   @override
///   String continueWith(String provider) => tr('continue_with', [provider]);
/// }
/// ```
class FiatOnrampStrings {
  /// The English texts.
  const FiatOnrampStrings();

  /// The amount field's label for screen readers.
  String get amountLabel => 'Amount to pay';

  /// The tooltip of the currency button.
  String get changeCurrency => 'Change currency';

  /// What the buyer gets, such as `You get about 97.90 USDT`.
  String youGetAbout(String amount) => 'You get about $amount';

  /// Shown while the first prices load.
  String get gettingPrices => 'Getting prices…';

  /// A token's name, such as `USDT on TRON`.
  String assetOnNetwork(String symbol, String network) => '$symbol on $network';

  /// Under the asset's name.
  String get deliveredToWallet => 'Goes straight to this wallet';

  /// The asset picker's title.
  String get chooseAsset => 'Choose what to buy';

  /// The currency picker's title.
  String get chooseCurrency => 'Choose a currency';

  /// The pickers' search hint.
  String get search => 'Search';

  /// Above the address selector.
  String get receiveAddress => 'Receive address';

  /// The address selector's hint.
  String get chooseAddress => 'Choose an address';

  /// The tooltip of the copy button beside an address.
  String get copyAddress => 'Copy address';

  /// Above the providers' offers.
  String get providerSection => 'PROVIDER';

  /// Under an offer's amount.
  String get feesIncluded => 'fees included';

  /// Marks the best offer.
  String get bestOffer => 'Best offer';

  /// How much less an offer delivers than the best, such as `-1.2%`.
  String belowBest(String percent) => '-$percent%';

  /// That the provider, not the wallet, handles the buyer's details.
  String partnerNotice(String provider) =>
      "You'll finish with $provider, a separate company. It checks your ID "
      'and handles your card; this wallet never sees those details.';

  /// The button that opens the provider's checkout.
  String continueWith(String provider) => 'Continue with $provider';

  /// The button before any provider has priced the purchase.
  String get continueLabel => 'Continue';

  /// Under the button.
  String get notAvailableEverywhere => 'Not available in every country.';

  /// The amount isn't a number.
  String get amountInvalid => 'Enter an amount';

  /// The amount is below the payment method's minimum.
  String amountBelowMinimum(String minimum) => 'The minimum is $minimum';

  /// The amount is above the payment method's maximum.
  String amountAboveMaximum(String maximum) => 'The maximum is $maximum';

  /// No provider answered.
  String get unavailable =>
      "Buying crypto isn't available right now. Please try again later.";

  /// The provider refused the on-ramp's credentials, which only its operator
  /// can fix.
  String get temporarilyUnavailable =>
      'Buying crypto is temporarily unavailable.';

  /// The wallet gave no address for the asset.
  String get noAddress => "This wallet couldn't give an address for this coin.";

  /// The button that retries what failed.
  String get retry => 'Try again';

  /// The order is open in the provider's page.
  String orderOpened(String provider) =>
      'Finish your purchase in the $provider window.';

  /// Shows the provider's page again, for example after the browser blocked
  /// it or the buyer closed it.
  String get openCheckout => 'Open checkout';

  /// The provider waits for the payment.
  String get orderPendingPayment => 'Waiting for your payment.';

  /// The provider has the payment and is sending the crypto.
  String get orderInProgress => 'Payment received. Your crypto is on its way.';

  /// The provider sent the crypto.
  String get orderSucceeded => 'Done. Your crypto was sent to this wallet.';

  /// The order ended without a purchase.
  String get orderFailed => "The order didn't go through.";

  /// The order's updates stopped arriving, and the app is reconnecting.
  String orderReconnecting(String provider) =>
      'Reconnecting to $provider. This status may be out of date.';

  /// The order's updates arrive again, but some may have been missed while
  /// they did not.
  String orderMayBeOutOfDate(String provider) =>
      'Updates from $provider may have been missed while the app was closed '
      'or offline. This status may be out of date.';

  /// The app no longer follows an order that has not ended.
  String orderNotTracked(String provider) =>
      'This order is no longer tracked here. Check with $provider for its '
      'status.';

  /// The app stopped following an order before the provider reported on it.
  String orderUnconfirmed(String provider) =>
      '$provider has not confirmed this order.';

  /// Starts over after an order.
  String get buyAgain => 'Buy again';

  /// Shown in the browser tab while the checkout page is prepared.
  String get openingCheckout => 'Opening checkout…';
}
