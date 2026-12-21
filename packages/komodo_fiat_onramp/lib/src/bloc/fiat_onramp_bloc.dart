import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:decimal/decimal.dart';
import 'package:equatable/equatable.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/src/fiat_onramp_repository.dart';
import 'package:komodo_fiat_onramp/src/host/fiat_onramp_host.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_amount.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_currency.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_offer.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_onramp_failure.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_order.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';
import 'package:logging/logging.dart';

part 'fiat_onramp_event.dart';
part 'fiat_onramp_state.dart';

/// Buying crypto with fiat: choosing what to buy and how to pay, pricing it
/// with each provider, and showing the order the buyer opened.
///
/// The bloc holds no UI. When [FiatOnrampState.checkout] changes to a page,
/// the host opens it in the platform browser, once. The repository, which
/// outlives the bloc, follows the order: [FiatOnrampState.order] shows it as
/// it changes, and again when a later bloc starts.
class FiatOnrampBloc extends Bloc<FiatOnrampEvent, FiatOnrampState> {
  /// Creates the bloc. The amount field starts at [initialAmount], and
  /// prices follow a typed amount once typing pauses for `amountDebounce`.
  FiatOnrampBloc({
    required this._repository,
    required this._wallet,
    required this._preferences,
    String initialAmount = '',
    this._amountDebounce = const Duration(milliseconds: 300),
  }) : super(FiatOnrampState(amountText: initialAmount)) {
    on<FiatOnrampStarted>(_onStarted, transformer: restartable());
    on<FiatOnrampSignInChanged>(_onSignInChanged);
    on<FiatOnrampFiatSelected>(_onFiatSelected);
    on<FiatOnrampAssetSelected>(_onAssetSelected);
    on<FiatOnrampAddressSelected>(_onAddressSelected);
    on<FiatOnrampAmountChanged>(_onAmountChanged);
    on<FiatOnrampOfferSelected>(_onOfferSelected);
    on<FiatOnrampRetried>(_onRetried);
    on<FiatOnrampSubmitted>(_onSubmitted, transformer: droppable());
    on<FiatOnrampOrderDismissed>(_onOrderDismissed);
    on<_OffersRequested>(_onOffersRequested, transformer: restartable());
    on<_AddressesRequested>(_onAddressesRequested, transformer: restartable());
    on<_OrdersWatched>(_onOrdersWatched);
    add(const _OrdersWatched());
  }

  final FiatOnrampRepository _repository;
  final FiatOnrampWallet _wallet;
  final FiatPreferenceStore _preferences;
  final Duration _amountDebounce;

  /// Goes up each time the signed-in wallet changes, so that what one wallet
  /// started is dropped once another wallet, or none, is signed in.
  int _signInGeneration = 0;

  static final _log = Logger('FiatOnrampBloc');

  Future<void> _onStarted(
    FiatOnrampStarted event,
    Emitter<FiatOnrampState> emit,
  ) async {
    emit(
      state.copyWith(
        catalogueStatus: FiatOnrampLoadStatus.loading,
        signedIn: event.signedIn,
        failure: () => null,
      ),
    );
    final catalogueLoad = _loadCatalogue();
    final savedCodeLoad = _savedFiatCode();
    final (List<FiatCurrency>, List<Asset>) catalogue;
    try {
      catalogue = await catalogueLoad;
    } on FiatOnrampFailure catch (failure) {
      if (emit.isDone) return;
      emit(
        state.copyWith(
          catalogueStatus: FiatOnrampLoadStatus.failure,
          failure: () => failure,
        ),
      );
      return;
    }
    if (emit.isDone) return;
    final (fiats, assets) = catalogue;

    final savedCode = await savedCodeLoad;
    final fiat =
        _find(fiats, (f) => f.code == savedCode) ??
        _find(fiats, (f) => f == state.fiat) ??
        fiats.first;
    final wanted = event.initialAsset ?? state.asset?.id;
    final asset = _find(assets, (a) => a.id == wanted) ?? assets.first;
    final assetChanged = asset.id != state.asset?.id;
    emit(
      state.copyWith(
        catalogueStatus: FiatOnrampLoadStatus.ready,
        fiats: fiats,
        assets: assets,
        fiat: () => fiat,
        asset: () => asset,
        addressesStatus: assetChanged ? FiatOnrampLoadStatus.initial : null,
        addresses: assetChanged ? () => null : null,
        address: assetChanged ? () => null : null,
      ),
    );
    if (state.signedIn && (assetChanged || state.address == null)) {
      add(const _AddressesRequested());
    }
    add(const _OffersRequested());
  }

  void _onSignInChanged(
    FiatOnrampSignInChanged event,
    Emitter<FiatOnrampState> emit,
  ) {
    if (!event.signedIn && !state.signedIn) return;
    _signInGeneration++;
    // Signing out, or in as another wallet, ends what was the last wallet's:
    // its addresses and its checkout. The repository shows the next wallet's
    // orders.
    emit(
      state.copyWith(
        signedIn: event.signedIn,
        addressesStatus: FiatOnrampLoadStatus.initial,
        addresses: () => null,
        address: () => null,
        checkout: () => null,
        checkoutFailure: () => null,
      ),
    );
    if (event.signedIn) add(const _AddressesRequested());
  }

  Future<void> _onFiatSelected(
    FiatOnrampFiatSelected event,
    Emitter<FiatOnrampState> emit,
  ) async {
    if (event.fiat == state.fiat) return;
    emit(
      state.copyWith(
        fiat: () => event.fiat,
        offers: const [],
        selectedOffer: () => null,
        checkoutFailure: () => null,
      ),
    );
    add(const _OffersRequested());
    try {
      await _fromHost(() => _preferences.saveFiatCode(event.fiat.code));
    } on _HostFault catch (fault) {
      _log.warning('Could not remember the fiat currency', fault.error);
    }
  }

  void _onAssetSelected(
    FiatOnrampAssetSelected event,
    Emitter<FiatOnrampState> emit,
  ) {
    final asset = _find(state.assets, (a) => a.id == event.asset);
    if (asset == null || asset.id == state.asset?.id) return;
    emit(
      state.copyWith(
        asset: () => asset,
        offers: const [],
        selectedOffer: () => null,
        addressesStatus: FiatOnrampLoadStatus.initial,
        addresses: () => null,
        address: () => null,
        checkoutFailure: () => null,
      ),
    );
    if (state.signedIn) add(const _AddressesRequested());
    add(const _OffersRequested());
  }

  void _onAddressSelected(
    FiatOnrampAddressSelected event,
    Emitter<FiatOnrampState> emit,
  ) {
    // Only one of the signed-in wallet's own addresses receives a purchase.
    final address = _find(
      state.addresses?.keys ?? const <PubkeyInfo>[],
      (a) => a.address == event.address.address,
    );
    if (address != null) emit(state.copyWith(address: () => address));
  }

  void _onAmountChanged(
    FiatOnrampAmountChanged event,
    Emitter<FiatOnrampState> emit,
  ) {
    if (event.text == state.amountText) return;
    emit(
      state.copyWith(amountText: event.text, checkoutFailure: () => null),
    );
    add(const _OffersRequested(debounce: true));
  }

  void _onOfferSelected(
    FiatOnrampOfferSelected event,
    Emitter<FiatOnrampState> emit,
  ) {
    final offer = _find(state.offers, (o) => o.method == event.offer.method);
    if (offer == null) return;
    emit(
      state.copyWith(
        selectedOffer: () => offer,
        chosenMethod: () => offer.method,
      ),
    );
  }

  void _onRetried(FiatOnrampRetried event, Emitter<FiatOnrampState> emit) {
    if (state.catalogueStatus != FiatOnrampLoadStatus.ready) {
      add(
        FiatOnrampStarted(
          signedIn: state.signedIn,
          initialAsset: state.asset?.id,
        ),
      );
      return;
    }
    if (state.offersStatus == FiatOnrampLoadStatus.failure) {
      add(const _OffersRequested());
    }
    if (state.addressesStatus == FiatOnrampLoadStatus.failure) {
      add(const _AddressesRequested());
    }
  }

  Future<void> _onOffersRequested(
    _OffersRequested event,
    Emitter<FiatOnrampState> emit,
  ) async {
    if (event.debounce) {
      await Future<void>.delayed(_amountDebounce);
      if (emit.isDone) return;
    }
    final fiat = state.fiat;
    final asset = state.asset;
    final amount = state.amount;
    if (state.catalogueStatus != FiatOnrampLoadStatus.ready ||
        fiat == null ||
        asset == null) {
      return;
    }
    if (amount == null || amount <= Decimal.zero) {
      emit(
        state.copyWith(
          offersStatus: FiatOnrampLoadStatus.initial,
          offers: const [],
          selectedOffer: () => null,
          failure: () => null,
        ),
      );
      return;
    }

    final estimate = _repository.estimatedOffers(
      fiat: fiat,
      asset: asset,
      amount: amount,
    );
    emit(
      state.copyWith(
        offersStatus: FiatOnrampLoadStatus.loading,
        offers: estimate ?? const [],
        selectedOffer: () => _keepSelection(estimate ?? const []),
        failure: () => null,
      ),
    );
    try {
      final offers = await _repository.offers(
        fiat: fiat,
        asset: asset,
        amount: amount,
      );
      if (emit.isDone) return;
      emit(
        state.copyWith(
          offersStatus: FiatOnrampLoadStatus.ready,
          offers: offers,
          selectedOffer: () => _keepSelection(offers),
        ),
      );
    } on FiatOnrampFailure catch (failure) {
      if (emit.isDone) return;
      emit(
        state.copyWith(
          offersStatus: FiatOnrampLoadStatus.failure,
          offers: const [],
          selectedOffer: () => null,
          failure: () => failure,
        ),
      );
    }
  }

  Future<void> _onAddressesRequested(
    _AddressesRequested event,
    Emitter<FiatOnrampState> emit,
  ) async {
    final asset = state.asset;
    if (!state.signedIn || asset == null) return;
    final generation = _signInGeneration;
    emit(
      state.copyWith(
        addressesStatus: FiatOnrampLoadStatus.loading,
        addresses: () => null,
        address: () => null,
      ),
    );
    try {
      final addresses = await _fromHost(() => _wallet.addressesFor(asset));
      if (emit.isDone ||
          generation != _signInGeneration ||
          state.asset?.id != asset.id) {
        return;
      }
      final first = addresses.keys.isEmpty ? null : addresses.keys.first;
      emit(
        state.copyWith(
          addressesStatus: first == null
              ? FiatOnrampLoadStatus.failure
              : FiatOnrampLoadStatus.ready,
          addresses: () => addresses,
          address: () => first,
        ),
      );
    } on _HostFault catch (fault) {
      _log.warning('No receive address for ${asset.id.id}', fault.error);
      if (emit.isDone || generation != _signInGeneration) return;
      emit(state.copyWith(addressesStatus: FiatOnrampLoadStatus.failure));
    }
  }

  Future<void> _onSubmitted(
    FiatOnrampSubmitted event,
    Emitter<FiatOnrampState> emit,
  ) async {
    if (!state.canSubmit) return;
    final offer = state.selectedOffer!;
    final address = state.address!;
    final generation = _signInGeneration;
    emit(
      state.copyWith(
        submitting: true,
        checkoutFailure: () => null,
        checkout: () => null,
      ),
    );
    try {
      final checkout = await _repository.createCheckout(
        offer: offer,
        address: address.address,
      );
      if (emit.isDone || generation != _signInGeneration) {
        // The page closed, or the wallet signed out or another signed in,
        // while the order opened. Its page never reaches the buyer, and
        // would pay into the last wallet's address, so its order is
        // forgotten.
        unawaited(_repository.orders.forget(checkout.orderId));
        if (!emit.isDone) emit(state.copyWith(submitting: false));
        return;
      }
      emit(state.copyWith(submitting: false, checkout: () => checkout));
    } on FiatOnrampFailure catch (failure) {
      if (emit.isDone) return;
      emit(
        state.copyWith(
          submitting: false,
          // A failure for the last wallet's order is not this wallet's.
          checkoutFailure: generation == _signInGeneration
              ? () => failure
              : null,
        ),
      );
    }
  }

  void _onOrderDismissed(
    FiatOnrampOrderDismissed event,
    Emitter<FiatOnrampState> emit,
  ) {
    // The repository keeps following an open order; the buyer just no
    // longer sees it.
    if (state.order case final order?) {
      unawaited(_repository.orders.dismiss(order.id));
    }
    emit(state.copyWith(checkout: () => null, checkoutFailure: () => null));
  }

  /// Shows the newest order the buyer has not dismissed, for as long as the
  /// bloc lives.
  Future<void> _onOrdersWatched(
    _OrdersWatched event,
    Emitter<FiatOnrampState> emit,
  ) => emit.forEach<List<FiatOrder>>(
    _repository.orders.watch(),
    onData: (orders) =>
        state.copyWith(order: () => _find(orders, (o) => !o.dismissed)),
  );

  /// The offer for the payment method the buyer chose, if it is still
  /// offered, or else the best offer.
  FiatOffer? _keepSelection(List<FiatOffer> offers) {
    final chosen = state.chosenMethod;
    return _find(
          offers,
          (o) =>
              o.method.providerId == chosen?.providerId &&
              o.method.id == chosen?.id,
        ) ??
        (offers.isEmpty ? null : offers.first);
  }

  /// The fiat currencies and the wallet's assets on offer. Throws a
  /// [FiatOnrampFailure] when either fails to load or is empty.
  Future<(List<FiatCurrency>, List<Asset>)> _loadCatalogue() async {
    final fiatsLoad = _repository.fiatCurrencies();
    final assetsLoad = _purchasableAssets();
    // Settle both loads before reading either, so that no failure goes
    // unhandled while the other is awaited.
    await Future.wait<void>([
      for (final load in <Future<Object?>>[fiatsLoad, assetsLoad])
        load.then<void>((_) {}, onError: (_) {}),
    ]);
    final fiats = await fiatsLoad;
    final assets = await assetsLoad;
    if (fiats.isEmpty || assets.isEmpty) throw const FiatProviderUnavailable();
    return (fiats, assets);
  }

  Future<List<Asset>> _purchasableAssets() async {
    final List<Asset> walletAssets;
    try {
      walletAssets = await _fromHost(_wallet.assets);
    } on _HostFault catch (fault) {
      _log.warning('The wallet listed no assets', fault.error);
      throw const FiatProviderUnavailable();
    }
    return _repository.purchasableAssets(walletAssets);
  }

  Future<String?> _savedFiatCode() async {
    try {
      return await _fromHost(_preferences.fiatCode);
    } on _HostFault catch (fault) {
      _log.warning('Could not read the fiat currency preference', fault.error);
      return null;
    }
  }

  /// [call] into the host's wallet or preferences. Whatever it throws, an
  /// `Error` included, comes back as a [_HostFault], so that no step is left
  /// loading.
  static Future<T> _fromHost<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(_HostFault(error), stackTrace);
    }
  }

  static T? _find<T>(Iterable<T> items, bool Function(T item) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }
}

/// Something the host's wallet or preferences threw.
final class _HostFault implements Exception {
  const _HostFault(this.error);

  final Object error;
}
