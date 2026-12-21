import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/src/host/fiat_onramp_host.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_currency.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_offer.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_onramp_failure.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_payment_method.dart';
import 'package:komodo_fiat_onramp/src/orders/fiat_order_book.dart';
import 'package:komodo_fiat_onramp/src/provider/fiat_onramp_provider.dart';
import 'package:logging/logging.dart';

/// The on-ramp providers a host offers, as one, and the orders placed
/// through them.
///
/// A host creates one when it starts and keeps it: its [orders] follow each
/// order placed through [createCheckout] until it ends, whatever page is
/// open, and again after a restart.
///
/// ```dart
/// final onramp = FiatOnrampRepository(providers: [transak],
///     orderStore: store, walletKeys: signedInWalletKeys);
/// final assets = await onramp.purchasableAssets(walletAssets);
/// final offers = await onramp.offers(fiat: usd, asset: assets.first,
///     amount: Decimal.fromInt(100));
/// final checkout = await onramp.createCheckout(offer: offers.first,
///     address: receiveAddress);
/// onramp.orders.watch().listen(print);
/// ```
///
/// A provider that fails is left out as long as another one answers. When
/// none does, a refusal the buyer should read wins over an outage. Every
/// failure reaches the caller as a [FiatOnrampFailure], whatever the provider
/// threw.
class FiatOnrampRepository {
  /// Creates a repository over [providers]. Currencies in
  /// [preferredFiatCodes] are listed first, in that order.
  ///
  /// Orders are kept in [orderStore], in memory by default, under the key
  /// of the wallet signed in: [walletKeys] reports each, and null while none
  /// is. A wallet's key must not change, across runs either. Without
  /// [walletKeys], one list serves every wallet.
  FiatOnrampRepository({
    required List<FiatOnrampProvider> providers,
    this.preferredFiatCodes = const ['USD', 'EUR', 'GBP'],
    FiatOrderStore? orderStore,
    Stream<String?>? walletKeys,
  }) : providers = List.unmodifiable(providers),
       orders = FiatOrderBook(
         providers: providers,
         store: orderStore,
         walletKeys: walletKeys,
       );

  /// The providers, in the order offers at equal prices are listed.
  final List<FiatOnrampProvider> providers;

  /// The currencies listed first.
  final List<String> preferredFiatCodes;

  /// The signed-in wallet's orders, followed until they end.
  final FiatOrderBook orders;

  /// Whether each provider sold each asset when last asked, so [offers]
  /// skips only the providers known not to sell the asset.
  final _sells = <String, Map<AssetId, bool>>{};
  List<FiatOffer>? _lastOffers;

  static final _log = Logger('FiatOnrampRepository');

  /// The currencies any provider accepts: [preferredFiatCodes] first, then
  /// the rest by code.
  Future<List<FiatCurrency>> fiatCurrencies() async {
    final lists = await _fromEachProvider((p) => p.fiatCurrencies());
    final byCode = <String, FiatCurrency>{
      for (final list in lists)
        for (final fiat in list) fiat.code: fiat,
    };
    int rank(FiatCurrency fiat) {
      final index = preferredFiatCodes.indexOf(fiat.code);
      return index < 0 ? preferredFiatCodes.length : index;
    }

    return byCode.values.toList()..sort(
      (a, b) => switch (rank(a).compareTo(rank(b))) {
        0 => a.code.compareTo(b.code),
        final order => order,
      },
    );
  }

  /// Which of [walletAssets] any provider sells, in their given order.
  Future<List<Asset>> purchasableAssets(Iterable<Asset> walletAssets) async {
    final candidates = walletAssets.toList();
    final lists = await _fromEachProvider((provider) async {
      final sold = await provider.purchasableAssets(candidates);
      final soldIds = {for (final asset in sold) asset.id};
      _sells.putIfAbsent(provider.id, () => {}).addAll({
        for (final asset in candidates) asset.id: soldIds.contains(asset.id),
      });
      return sold;
    });
    final sold = {
      for (final list in lists)
        for (final asset in list) asset.id,
    };
    return [
      for (final asset in candidates)
        if (sold.contains(asset.id)) asset,
    ];
  }

  /// The last offers for [fiat] and [asset], scaled to [amount], to show
  /// while [offers] asks the providers. Null when there are none to scale.
  List<FiatOffer>? estimatedOffers({
    required FiatCurrency fiat,
    required Asset asset,
    required Decimal amount,
  }) {
    final last = _lastOffers;
    if (last == null || amount <= Decimal.zero) return null;
    // The last offers all price one request.
    final reference = last.first.quote;
    if (reference.fiat != fiat ||
        reference.asset.id != asset.id ||
        reference.fiatAmount <= Decimal.zero) {
      return null;
    }
    return _ranked([
      for (final offer in last)
        FiatOffer(
          quote: FiatQuote(
            method: offer.method,
            fiat: fiat,
            asset: offer.quote.asset,
            fiatAmount: amount,
            cryptoAmount:
                offer.quote.cryptoAmount *
                (amount / offer.quote.fiatAmount).toDecimal(
                  scaleOnInfinitePrecision: _scale,
                ),
          ),
          isEstimate: true,
        ),
    ]);
  }

  /// Every provider's offers for [amount] of [fiat] in [asset], best first.
  /// A payment method that can't be priced is left out.
  Future<List<FiatOffer>> offers({
    required FiatCurrency fiat,
    required Asset asset,
    required Decimal amount,
  }) async {
    final failures = <FiatOnrampFailure>[];
    Future<List<FiatQuote>> quotesFrom(FiatOnrampProvider provider) async {
      final methods = await _attempt(
        provider,
        () => provider.paymentMethods(fiat: fiat, asset: asset),
        failures,
      );
      final quotes = await Future.wait([
        for (final method in methods ?? const <FiatPaymentMethod>[])
          _attempt(
            provider,
            () => provider.quote(
              method: method,
              fiat: fiat,
              asset: asset,
              amount: amount,
            ),
            failures,
          ),
      ]);
      return quotes.nonNulls.toList();
    }

    final perProvider = await Future.wait([
      for (final provider in providers)
        if (_sells[provider.id]?[asset.id] ?? true) quotesFrom(provider),
    ]);
    final offers = _ranked([
      for (final quotes in perProvider)
        for (final quote in quotes) FiatOffer(quote: quote),
    ]);
    if (offers.isEmpty && failures.isNotEmpty) throw _mostTelling(failures);
    _lastOffers = offers.isEmpty ? null : offers;
    return offers;
  }

  /// Opens an order for exactly what [offer] prices, delivered to [address],
  /// and returns its checkout page. [orders] follows the order from then on.
  /// An estimate can't be bought.
  Future<FiatCheckout> createCheckout({
    required FiatOffer offer,
    required String address,
  }) async {
    if (offer.isEstimate) {
      throw ArgumentError.value(offer, 'offer', 'is an estimate');
    }
    final provider = _provider(offer.method.providerId);
    final checkout = await _ask(
      provider,
      () => provider.createCheckout(quote: offer.quote, address: address),
    );
    orders.open(checkout);
    return checkout;
  }

  /// Stops following orders. The repository is not used after this.
  Future<void> dispose() => orders.dispose();

  FiatOnrampProvider _provider(String id) => providers.firstWhere(
    (provider) => provider.id == id,
    orElse: () => throw FiatProviderUnavailable(providerId: id),
  );

  /// [load] from each provider, leaving out those that fail unless all do.
  Future<List<T>> _fromEachProvider<T extends Object>(
    Future<T> Function(FiatOnrampProvider provider) load,
  ) async {
    final failures = <FiatOnrampFailure>[];
    final results = await Future.wait([
      for (final provider in providers)
        _attempt(provider, () => load(provider), failures),
    ]);
    final answered = results.nonNulls.toList();
    if (answered.isNotEmpty) return answered;
    throw failures.isEmpty
        ? const FiatProviderUnavailable()
        : _mostTelling(failures);
  }

  /// [call]'s answer, or null when it fails, adding the failure to
  /// [failures].
  static Future<T?> _attempt<T extends Object>(
    FiatOnrampProvider provider,
    Future<T> Function() call,
    List<FiatOnrampFailure> failures,
  ) async {
    try {
      return await _ask(provider, call);
    } on FiatOnrampFailure catch (failure) {
      _log.warning('${provider.id}: $failure');
      failures.add(failure);
      return null;
    }
  }

  /// [call]'s answer, with anything [provider] throws as a
  /// [FiatOnrampFailure], so a provider's own fault can't stall the buyer.
  static Future<T> _ask<T>(
    FiatOnrampProvider provider,
    Future<T> Function() call,
  ) async {
    try {
      return await call();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _failureOf(provider, error, stackTrace),
        stackTrace,
      );
    }
  }

  /// [error] from [provider] as a failure. Anything but a failure is a fault
  /// in the provider, which is logged and leaves it unavailable.
  static FiatOnrampFailure _failureOf(
    FiatOnrampProvider provider,
    Object error,
    StackTrace stackTrace,
  ) {
    if (error is FiatOnrampFailure) return error;
    _log.severe(
      '${provider.id} failed with ${error.runtimeType}',
      null,
      stackTrace,
    );
    return FiatProviderUnavailable(providerId: provider.id);
  }

  /// The failure to report when every attempt failed: a refusal says why,
  /// so it wins over an outage.
  static FiatOnrampFailure _mostTelling(List<FiatOnrampFailure> failures) =>
      failures.whereType<FiatProviderRejected>().firstOrNull ??
      failures.firstWhere(
        (failure) =>
            failure is FiatProviderUnavailable && failure.credentialsRejected,
        orElse: () => failures.first,
      );

  /// [offers] best first, each compared with the best.
  static List<FiatOffer> _ranked(List<FiatOffer> offers) {
    if (offers.isEmpty) return offers;
    final sorted = [...offers]
      ..sort((a, b) => b.quote.cryptoAmount.compareTo(a.quote.cryptoAmount));
    final best = sorted.first.quote.cryptoAmount;
    return [
      for (final offer in sorted)
        offer.comparedAt(
          offer.quote.cryptoAmount == best
              ? Decimal.zero
              : ((offer.quote.cryptoAmount - best) / best).toDecimal(
                  scaleOnInfinitePrecision: _scale,
                ),
        ),
    ];
  }

  static const _scale = 18;
}
