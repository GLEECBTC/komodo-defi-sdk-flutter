import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:mocktail/mocktail.dart';

import '../fake_fiat_provider.dart';
import '../fixtures.dart';

/// A repository whose answers a test sets.
class MockRepository extends Mock implements FiatOnrampRepository {}

/// A wallet whose answers a test sets.
class MockWallet extends Mock implements FiatOnrampWallet {}

/// A preference store whose answers a test sets.
class MockPreferences extends Mock implements FiatPreferenceStore {}

/// Bitcoin, which the on-ramp sells.
final Asset btc = registryAssets['BTC'];

/// Ether, which the on-ramp sells.
final Asset eth = registryAssets['ETH'];

/// An asset the wallet holds that the on-ramp does not sell.
final Asset trx = registryAssets['TRX'];

/// Card payments, from 30 to 3000.
final FiatPaymentMethod card = paymentMethod(
  'credit_debit_card',
  limit: FiatLimit(min: dec('30'), max: dec('3000')),
);

/// SEPA transfers, without limits.
final FiatPaymentMethod sepa = paymentMethod('sepa_bank_transfer');

/// The offers for [amount] of [fiat] in [asset], or estimates of them:
/// SEPA, the best, then card.
List<FiatOffer> offersOf(
  String amount, {
  FiatCurrency fiat = eur,
  Asset? asset,
  bool estimate = false,
}) {
  FiatOffer offer(FiatPaymentMethod method, String rate, String relative) =>
      FiatOffer(
        quote: FiatQuote(
          method: method,
          fiat: fiat,
          asset: asset ?? btc,
          fiatAmount: dec(amount),
          cryptoAmount: dec(amount) * dec(rate),
        ),
        relativeToBest: dec(relative),
        isEstimate: estimate,
      );
  return [offer(sepa, '0.00002', '0'), offer(card, '0.000019', '-0.05')];
}

/// The buyer's receive addresses for [asset].
AssetPubkeys addressesOf(Asset asset) =>
    pubkeysOf(asset, ['${asset.id.id}-receive-1', '${asset.id.id}-receive-2']);

/// The checkout page of an order.
final FiatCheckout checkout = FiatCheckout(
  providerId: 'transak',
  providerName: 'Transak',
  orderId: 'order-1',
  url: Uri.parse('https://global.transak.com?apiKey=key&sessionId=session'),
  trackingRef: 'key_order-1',
);

/// When the orders in these tests are opened and reported on.
final DateTime openedAt = DateTime.utc(2026, 12, 21, 15);

/// The order opened at [checkout].
FiatOrder get openedOrder => FiatOrder.opened(checkout, openedAt);

/// A signed-in buyer about to pay [amountText] EUR for BTC with the best
/// offer.
FiatOnrampState readyState({String amountText = '100'}) {
  final offers = offersOf(amountText);
  final addresses = addressesOf(btc);
  return FiatOnrampState(
    catalogueStatus: FiatOnrampLoadStatus.ready,
    fiats: const [usd, eur],
    assets: [btc, eth],
    fiat: eur,
    asset: btc,
    amountText: amountText,
    offersStatus: FiatOnrampLoadStatus.ready,
    offers: offers,
    selectedOffer: offers.first,
    signedIn: true,
    addressesStatus: FiatOnrampLoadStatus.ready,
    addresses: addresses,
    address: addresses.keys.first,
  );
}

/// Registers what mocktail needs to match any argument.
void registerFallbacks() {
  registerFallbackValue(eur);
  registerFallbackValue(btc);
  registerFallbackValue(Decimal.zero);
  registerFallbackValue(const <Asset>[]);
  registerFallbackValue(offersOf('100').first);
  registerFallbackValue(checkout);
}

/// The host and repository of a working on-ramp: the wallet holds BTC, ETH
/// and TRX, the on-ramp takes USD and EUR and sells BTC and ETH, and nothing
/// is saved.
class OnrampMocks {
  /// Creates the mocks.
  OnrampMocks() {
    when(repository.fiatCurrencies).thenAnswer((_) async => const [usd, eur]);
    when(wallet.assets).thenAnswer((_) async => [btc, eth, trx]);
    when(
      () => repository.purchasableAssets(any()),
    ).thenAnswer((_) async => [btc, eth]);
    when(preferences.fiatCode).thenAnswer((_) async => null);
    when(() => preferences.saveFiatCode(any())).thenAnswer((_) async {});
    when(() => wallet.addressesFor(any())).thenAnswer(
      (invocation) async =>
          addressesOf(invocation.positionalArguments.single as Asset),
    );
    when(estimate).thenReturn(null);
    when(offers).thenAnswer(
      (invocation) async => offersOf(
        (invocation.namedArguments[#amount]! as Decimal).toString(),
        fiat: invocation.namedArguments[#fiat]! as FiatCurrency,
        asset: invocation.namedArguments[#asset]! as Asset,
      ),
    );
    // Like the repository, opening a checkout records its order.
    when(createCheckout).thenAnswer((_) async {
      orders.open(checkout);
      return checkout;
    });
    when(() => repository.orders).thenReturn(orders);
  }

  /// The repository.
  final MockRepository repository = MockRepository();

  /// The wallet.
  final MockWallet wallet = MockWallet();

  /// The preference store.
  final MockPreferences preferences = MockPreferences();

  /// The provider of the orders the buyer opens: [FakeFiatProvider.feeds]
  /// reports on them.
  final FakeFiatProvider provider = FakeFiatProvider('transak');

  /// The repository's orders, followed through [provider]. Feeds reopen at
  /// once and the clock stands at [openedAt].
  late final FiatOrderBook orders = FiatOrderBook(
    providers: [provider],
    retry: const FiatRetryPolicy(first: Duration.zero),
    now: () => openedAt,
  );

  /// A call to [FiatOnrampRepository.estimatedOffers], for `when`.
  List<FiatOffer>? estimate() => repository.estimatedOffers(
    fiat: any(named: 'fiat'),
    asset: any(named: 'asset'),
    amount: any(named: 'amount'),
  );

  /// A call to [FiatOnrampRepository.offers], for `when`.
  Future<List<FiatOffer>> offers() => repository.offers(
    fiat: any(named: 'fiat'),
    asset: any(named: 'asset'),
    amount: any(named: 'amount'),
  );

  /// A call to [FiatOnrampRepository.createCheckout], for `when`.
  Future<FiatCheckout> createCheckout() => repository.createCheckout(
    offer: any(named: 'offer'),
    address: any(named: 'address'),
  );

  /// A bloc over the mocks, starting with [initialAmount] typed.
  FiatOnrampBloc bloc({String initialAmount = ''}) => FiatOnrampBloc(
    repository: repository,
    wallet: wallet,
    preferences: preferences,
    initialAmount: initialAmount,
    amountDebounce: Duration.zero,
  );
}
