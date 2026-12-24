part of 'fiat_onramp_bloc.dart';

/// How far a load has got.
enum FiatOnrampLoadStatus {
  /// Not started.
  initial,

  /// Under way.
  loading,

  /// Done.
  ready,

  /// Failed.
  failure,
}

/// The on-ramp's selections, prices and order.
final class FiatOnrampState extends Equatable {
  /// Creates a state. Only tests and [copyWith] need more than the defaults.
  const FiatOnrampState({
    this.catalogueStatus = FiatOnrampLoadStatus.initial,
    this.fiats = const [],
    this.assets = const [],
    this.fiat,
    this.asset,
    this.amountText = '',
    this.offersStatus = FiatOnrampLoadStatus.initial,
    this.offers = const [],
    this.selectedOffer,
    this.chosenMethod,
    this.failure,
    this.signedIn = false,
    this.addressesStatus = FiatOnrampLoadStatus.initial,
    this.addresses,
    this.address,
    this.submitting = false,
    this.checkoutFailure,
    this.checkout,
    this.order,
  });

  /// Whether the currencies and assets have loaded.
  final FiatOnrampLoadStatus catalogueStatus;

  /// The currencies the buyer can pay in.
  final List<FiatCurrency> fiats;

  /// The assets the buyer can buy.
  final List<Asset> assets;

  /// The currency the buyer pays in.
  final FiatCurrency? fiat;

  /// The asset the buyer buys.
  final Asset? asset;

  /// The amount field's text.
  final String amountText;

  /// Whether [offers] are for the current selections.
  final FiatOnrampLoadStatus offersStatus;

  /// The priced ways to pay, best first.
  final List<FiatOffer> offers;

  /// The way the buyer pays.
  final FiatOffer? selectedOffer;

  /// The payment method the buyer chose, if they chose one. New prices keep
  /// it selected while it is offered.
  final FiatPaymentMethod? chosenMethod;

  /// Why the currencies, assets or offers failed to load.
  final FiatOnrampFailure? failure;

  /// Whether a wallet is signed in.
  final bool signedIn;

  /// Whether [addresses] have loaded.
  final FiatOnrampLoadStatus addressesStatus;

  /// The buyer's receive addresses for [asset].
  final AssetPubkeys? addresses;

  /// The address that receives the purchase.
  final PubkeyInfo? address;

  /// Whether an order is being opened.
  final bool submitting;

  /// Why the last order could not be opened.
  final FiatOnrampFailure? checkoutFailure;

  /// The checkout page of the order this bloc opened last, which the host
  /// opens once. Pages are never stored, so an order shown after a restart
  /// has none.
  final FiatCheckout? checkout;

  /// The order shown: the newest one the buyer has not dismissed, as the
  /// repository follows it.
  final FiatOrder? order;

  /// The amount typed, or null when it isn't one.
  Decimal? get amount => parseFiatAmount(amountText);

  /// The selected payment method's limits.
  FiatLimit? get limit => selectedOffer?.method.limit;

  /// What is wrong with the amount typed, if anything.
  FiatAmountError? get amountError => FiatAmountError.of(amountText, limit);

  /// Whether the offers are loading or being updated.
  bool get isPricing => offersStatus == FiatOnrampLoadStatus.loading;

  /// Whether the buyer can continue to the provider: the selected offer is a
  /// real quote for exactly the currency, asset and amount on screen.
  bool get canSubmit {
    final amount = this.amount;
    final offer = selectedOffer;
    final fiat = this.fiat;
    final asset = this.asset;
    return catalogueStatus == FiatOnrampLoadStatus.ready &&
        offersStatus == FiatOnrampLoadStatus.ready &&
        signedIn &&
        address != null &&
        !submitting &&
        offer != null &&
        !offer.isEstimate &&
        amount != null &&
        amount > Decimal.zero &&
        amountError == null &&
        fiat != null &&
        asset != null &&
        offer.quote.prices(fiat: fiat, asset: asset.id, amount: amount);
  }

  /// A copy with the given fields replaced. Nullable fields take a function,
  /// so that they can be set to null.
  FiatOnrampState copyWith({
    FiatOnrampLoadStatus? catalogueStatus,
    List<FiatCurrency>? fiats,
    List<Asset>? assets,
    FiatCurrency? Function()? fiat,
    Asset? Function()? asset,
    String? amountText,
    FiatOnrampLoadStatus? offersStatus,
    List<FiatOffer>? offers,
    FiatOffer? Function()? selectedOffer,
    FiatPaymentMethod? Function()? chosenMethod,
    FiatOnrampFailure? Function()? failure,
    bool? signedIn,
    FiatOnrampLoadStatus? addressesStatus,
    AssetPubkeys? Function()? addresses,
    PubkeyInfo? Function()? address,
    bool? submitting,
    FiatOnrampFailure? Function()? checkoutFailure,
    FiatCheckout? Function()? checkout,
    FiatOrder? Function()? order,
  }) => FiatOnrampState(
    catalogueStatus: catalogueStatus ?? this.catalogueStatus,
    fiats: fiats ?? this.fiats,
    assets: assets ?? this.assets,
    fiat: fiat == null ? this.fiat : fiat(),
    asset: asset == null ? this.asset : asset(),
    amountText: amountText ?? this.amountText,
    offersStatus: offersStatus ?? this.offersStatus,
    offers: offers ?? this.offers,
    selectedOffer: selectedOffer == null ? this.selectedOffer : selectedOffer(),
    chosenMethod: chosenMethod == null ? this.chosenMethod : chosenMethod(),
    failure: failure == null ? this.failure : failure(),
    signedIn: signedIn ?? this.signedIn,
    addressesStatus: addressesStatus ?? this.addressesStatus,
    addresses: addresses == null ? this.addresses : addresses(),
    address: address == null ? this.address : address(),
    submitting: submitting ?? this.submitting,
    checkoutFailure: checkoutFailure == null
        ? this.checkoutFailure
        : checkoutFailure(),
    checkout: checkout == null ? this.checkout : checkout(),
    order: order == null ? this.order : order(),
  );

  @override
  List<Object?> get props => [
    catalogueStatus,
    fiats,
    assets,
    fiat,
    asset,
    amountText,
    offersStatus,
    offers,
    selectedOffer,
    chosenMethod,
    failure,
    signedIn,
    addressesStatus,
    addresses,
    address,
    submitting,
    checkoutFailure,
    checkout,
    order,
  ];
}
