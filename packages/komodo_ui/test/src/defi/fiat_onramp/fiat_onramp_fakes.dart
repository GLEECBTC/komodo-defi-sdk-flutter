import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/komodo_ui.dart';

/// Real coin configs from the coins repository, built as the SDK's asset
/// registry builds them, so that a token knows its parent.
final Map<String, Asset> testAssets = () {
  final configs = (jsonDecode(
    File('test/src/defi/fiat_onramp/fixtures/coins_config.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>).cast<String, Map<String, dynamic>>();
  final knownIds = {
    for (final config in configs.values) AssetId.parse(config, knownIds: null),
  };
  return {
    for (final MapEntry(:key, :value) in configs.entries)
      key: Asset.fromJson(value, knownIds: knownIds),
  };
}();

/// Bitcoin.
Asset get btc => testAssets['BTC']!;

/// Tether on TRON.
Asset get usdtTrc20 => testAssets['USDT-TRC20']!;

/// Fiat currencies.
const eur = FiatCurrency(code: 'EUR', name: 'Euro');

/// Fiat currencies.
const usd = FiatCurrency(code: 'USD', name: 'US Dollar');

/// [value] as a decimal.
Decimal dec(String value) => Decimal.parse(value);

/// A payment method of the fake provider.
FiatPaymentMethod method(String id, {String? name, FiatLimit? limit}) =>
    FiatPaymentMethod(
      providerId: FakeProvider.providerId,
      providerName: FakeProvider.providerName,
      id: id,
      name: name ?? id,
      limit: limit,
    );

/// An offer of [crypto] of [asset] for [amount] of [fiat].
FiatOffer offer({
  Asset? asset,
  FiatCurrency fiat = eur,
  String amount = '100',
  String crypto = '97.9',
  FiatPaymentMethod? paidWith,
  Decimal? relativeToBest,
}) => FiatOffer(
  quote: FiatQuote(
    method: paidWith ?? method('card'),
    fiat: fiat,
    asset: asset ?? btc,
    fiatAmount: dec(amount),
    cryptoAmount: dec(crypto),
  ),
  relativeToBest: relativeToBest,
);

/// A provider whose answers a test sets.
class FakeProvider implements FiatOnrampProvider {
  /// The provider's id.
  static const providerId = 'fakepay';

  /// The provider's name.
  static const providerName = 'FakePay';

  @override
  String get id => providerId;

  @override
  String get name => providerName;

  /// The crypto one unit of fiat buys, by payment method.
  Map<String, String> rates = {'card': '0.979', 'bank': '0.99'};

  /// What [fiatCurrencies] throws, if anything.
  FiatOnrampFailure? catalogueError;

  /// What [createCheckout] throws, if anything.
  FiatOnrampFailure? checkoutError;

  /// What [createCheckout] waits for before it answers, if anything.
  Future<void>? checkoutGate;

  /// The checkouts opened.
  final List<(FiatQuote, String)> checkouts = [];

  /// What [watchOrder] reports for every order it follows.
  final StreamController<FiatOrderUpdate> updates =
      StreamController<FiatOrderUpdate>.broadcast();

  /// Reports [status] for every order followed.
  void report(FiatOrderStatus status) =>
      updates.add(FiatOrderStatusReported(status));

  /// The checkout page every order opens.
  static final checkoutUrl = Uri.parse('https://checkout.example.com/order');

  @override
  Future<List<FiatCurrency>> fiatCurrencies() async {
    if (catalogueError case final error?) throw error;
    return const [eur, usd];
  }

  @override
  Future<List<Asset>> purchasableAssets(Iterable<Asset> walletAssets) async =>
      walletAssets.toList();

  @override
  Future<List<FiatPaymentMethod>> paymentMethods({
    required FiatCurrency fiat,
    required Asset asset,
  }) async => [for (final id in rates.keys) method(id)];

  @override
  Future<FiatQuote> quote({
    required FiatPaymentMethod method,
    required FiatCurrency fiat,
    required Asset asset,
    required Decimal amount,
  }) async => FiatQuote(
    method: method,
    fiat: fiat,
    asset: asset,
    fiatAmount: amount,
    cryptoAmount: amount * dec(rates[method.id]!),
  );

  @override
  Future<FiatCheckout> createCheckout({
    required FiatQuote quote,
    required String address,
  }) async {
    await checkoutGate;
    if (checkoutError case final error?) throw error;
    checkouts.add((quote, address));
    return FiatCheckout(
      providerId: id,
      providerName: name,
      orderId: 'order-${checkouts.length}',
      url: checkoutUrl,
      trackingRef: 'feed-${checkouts.length}',
    );
  }

  @override
  Stream<FiatOrderUpdate> watchOrder(FiatOrder order) => updates.stream;
}

/// A wallet holding [assets], with one address each.
class FakeWallet implements FiatOnrampWallet {
  /// Creates a wallet holding [assets].
  FakeWallet(this.held);

  /// The assets held.
  final List<Asset> held;

  @override
  Future<List<Asset>> assets() async => held;

  @override
  Future<AssetPubkeys> addressesFor(Asset asset) async => AssetPubkeys(
    assetId: asset.id,
    keys: [
      PubkeyInfo(
        address: 'address-of-${asset.id.id}',
        derivationPath: null,
        chain: null,
        balance: BalanceInfo.zero(),
        coinTicker: asset.id.id,
      ),
    ],
    availableAddressesCount: 1,
    syncStatus: SyncStatusEnum.success,
  );
}

/// Remembers the fiat currency in memory.
class FakePreferences implements FiatPreferenceStore {
  String? _code;

  @override
  Future<String?> fiatCode() async => _code;

  @override
  Future<void> saveFiatCode(String code) async => _code = code;
}

/// Records what the view asks of the launcher.
class FakeLauncher implements FiatCheckoutLauncher {
  /// Every call, in order.
  final List<String> calls = [];

  @override
  void prepare({String? placeholder}) => calls.add('prepare');

  @override
  Future<bool> open(Uri url) async {
    calls.add('open $url');
    return true;
  }

  @override
  void cancel() => calls.add('cancel');
}

/// [child] in an app, as a host shows it.
Widget testApp(Widget child) => MaterialApp(home: Scaffold(body: child));

/// Lets the bloc and the animations catch up, without waiting for the
/// progress indicators to stop.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
