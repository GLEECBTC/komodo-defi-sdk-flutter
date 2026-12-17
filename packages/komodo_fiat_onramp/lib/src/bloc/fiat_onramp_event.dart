part of 'fiat_onramp_bloc.dart';

/// Something the buyer or the host did on the on-ramp.
sealed class FiatOnrampEvent extends Equatable {
  const FiatOnrampEvent();

  @override
  List<Object?> get props => const [];
}

/// The on-ramp opened. Loads the currencies and assets, then prices
/// [initialAsset], or the first asset when there is none or it isn't sold.
final class FiatOnrampStarted extends FiatOnrampEvent {
  /// Starts the on-ramp for a host whose wallet is [signedIn] or not.
  const FiatOnrampStarted({required this.signedIn, this.initialAsset});

  /// Whether a wallet is signed in, so receive addresses can be read.
  final bool signedIn;

  /// The asset to show first.
  final AssetId? initialAsset;

  @override
  List<Object?> get props => [signedIn, initialAsset];
}

/// The signed-in wallet changed: a wallet signed in or out, or another
/// wallet signed in. Send it each time the signed-in wallet changes.
final class FiatOnrampSignInChanged extends FiatOnrampEvent {
  /// Reports that a wallet, maybe another one, is [signedIn], or that none
  /// is.
  const FiatOnrampSignInChanged({required this.signedIn});

  /// Whether a wallet is signed in.
  final bool signedIn;

  @override
  List<Object?> get props => [signedIn];
}

/// The buyer chose the currency to pay in.
final class FiatOnrampFiatSelected extends FiatOnrampEvent {
  /// Selects [fiat].
  const FiatOnrampFiatSelected(this.fiat);

  /// The currency.
  final FiatCurrency fiat;

  @override
  List<Object?> get props => [fiat];
}

/// The buyer chose the asset to buy.
final class FiatOnrampAssetSelected extends FiatOnrampEvent {
  /// Selects [asset].
  const FiatOnrampAssetSelected(this.asset);

  /// The asset.
  final AssetId asset;

  @override
  List<Object?> get props => [asset];
}

/// The buyer chose the address that receives the purchase.
final class FiatOnrampAddressSelected extends FiatOnrampEvent {
  /// Selects [address].
  const FiatOnrampAddressSelected(this.address);

  /// The address.
  final PubkeyInfo address;

  @override
  List<Object?> get props => [address];
}

/// The buyer typed an amount.
final class FiatOnrampAmountChanged extends FiatOnrampEvent {
  /// Reports the amount field's [text].
  const FiatOnrampAmountChanged(this.text);

  /// The text as typed.
  final String text;

  @override
  List<Object?> get props => [text];
}

/// The buyer chose how to pay.
final class FiatOnrampOfferSelected extends FiatOnrampEvent {
  /// Selects [offer].
  const FiatOnrampOfferSelected(this.offer);

  /// The offer.
  final FiatOffer offer;

  @override
  List<Object?> get props => [offer];
}

/// The buyer asked to try again after a failure.
final class FiatOnrampRetried extends FiatOnrampEvent {
  /// Retries whatever failed.
  const FiatOnrampRetried();
}

/// The buyer asked to continue to the provider's checkout.
final class FiatOnrampSubmitted extends FiatOnrampEvent {
  /// Opens an order for the selected offer.
  const FiatOnrampSubmitted();
}

/// The buyer dismissed the order's outcome, to buy again.
final class FiatOnrampOrderDismissed extends FiatOnrampEvent {
  /// Clears the order.
  const FiatOnrampOrderDismissed();
}

final class _OffersRequested extends FiatOnrampEvent {
  const _OffersRequested({this.debounce = false});

  final bool debounce;

  @override
  List<Object?> get props => [debounce];
}

final class _AddressesRequested extends FiatOnrampEvent {
  const _AddressesRequested();
}

/// Follows [checkout]'s order, or, when it is null, stops following one.
final class _OrderWatchRequested extends FiatOnrampEvent {
  const _OrderWatchRequested(this.checkout);

  final FiatCheckout? checkout;

  @override
  List<Object?> get props => [checkout];
}
