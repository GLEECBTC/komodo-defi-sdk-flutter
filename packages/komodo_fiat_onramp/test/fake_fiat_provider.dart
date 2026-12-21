import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';

import 'fixtures.dart';

/// A provider whose answers a test sets, and which records what it is asked.
class FakeFiatProvider implements FiatOnrampProvider {
  /// Creates the provider [id]. It takes [fiats], sells the assets with the
  /// tickers in [sells] (every asset when null), and offers a payment method
  /// for each of [rates], which give the crypto one unit of fiat buys.
  FakeFiatProvider(
    this.id, {
    this.fiats = const [usd, eur],
    Set<String>? sells,
    Map<String, String> rates = const {'card': '0.001'},
  }) : sells = sells?.map((ticker) => registryAssets[ticker].id).toSet(),
       rates = {
         for (final MapEntry(:key, :value) in rates.entries) key: dec(value),
       };

  @override
  final String id;

  @override
  String get name => 'Provider $id';

  /// The currencies it takes.
  List<FiatCurrency> fiats;

  /// What it sells, or null for everything.
  Set<AssetId>? sells;

  /// The crypto one unit of fiat buys, by payment method.
  Map<String, Decimal> rates;

  /// What a call throws instead of answering, by its name in [calls], or by
  /// `quote <method>` for one payment method's quotes.
  final Map<String, Never Function()> failures = {};

  /// Every call, as its name and what it was asked.
  final List<String> calls = [];

  /// The quote and address of each checkout opened.
  final List<(FiatQuote, String)> checkouts = [];

  /// The order of each feed [watchOrder] opened, in order.
  final List<FiatOrder> watched = [];

  /// Each feed [watchOrder] opened, in order, for the test to report on.
  final List<StreamController<FiatOrderUpdate>> feeds = [];

  /// Its payment method [methodId].
  FiatPaymentMethod method(String methodId) =>
      paymentMethod(methodId, providerId: id, providerName: name);

  /// The calls whose name is [name].
  List<String> callsTo(String name) => [
    for (final call in calls)
      if (call == name || call.startsWith('$name ')) call,
  ];

  void _record(String call, [String? failureKey]) {
    calls.add(call);
    failures[call.split(' ').first]?.call();
    if (failureKey != null) failures[failureKey]?.call();
  }

  @override
  Future<List<FiatCurrency>> fiatCurrencies() async {
    _record('fiatCurrencies');
    return fiats;
  }

  @override
  Future<List<Asset>> purchasableAssets(Iterable<Asset> walletAssets) async {
    final candidates = walletAssets.toList();
    _record('purchasableAssets ${candidates.map((a) => a.id.id).join(',')}');
    return [
      for (final asset in candidates)
        if (sells?.contains(asset.id) ?? true) asset,
    ];
  }

  @override
  Future<List<FiatPaymentMethod>> paymentMethods({
    required FiatCurrency fiat,
    required Asset asset,
  }) async {
    _record('paymentMethods ${fiat.code} ${asset.id.id}');
    if (!fiats.contains(fiat)) return const [];
    return [for (final methodId in rates.keys) method(methodId)];
  }

  @override
  Future<FiatQuote> quote({
    required FiatPaymentMethod method,
    required FiatCurrency fiat,
    required Asset asset,
    required Decimal amount,
  }) async {
    _record(
      'quote ${method.id} ${fiat.code} ${asset.id.id} $amount',
      'quote ${method.id}',
    );
    return FiatQuote(
      method: method,
      fiat: fiat,
      asset: asset,
      fiatAmount: amount,
      cryptoAmount: amount * rates[method.id]!,
    );
  }

  @override
  Future<FiatCheckout> createCheckout({
    required FiatQuote quote,
    required String address,
  }) async {
    _record('createCheckout ${quote.method.id} $address');
    checkouts.add((quote, address));
    return FiatCheckout(
      providerId: id,
      providerName: name,
      orderId: 'order-${checkouts.length}',
      url: Uri.parse('https://checkout.example.com/$id'),
      trackingRef: '$id-feed-${checkouts.length}',
    );
  }

  @override
  Stream<FiatOrderUpdate> watchOrder(FiatOrder order) {
    _record('watchOrder ${order.id}');
    watched.add(order);
    final feed = StreamController<FiatOrderUpdate>();
    feeds.add(feed);
    return feed.stream;
  }
}
