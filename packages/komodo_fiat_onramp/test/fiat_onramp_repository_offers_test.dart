import 'dart:async';

import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

import 'fake_fiat_provider.dart';
import 'fixtures.dart';

const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
const _belowMinimum = FiatProviderRejected(
  providerId: 'a',
  message: 'Minimum purchase is 30 EUR',
  statusCode: 400,
);

/// Each offer as `<provider>/<method> <crypto> <relative to best>`.
List<String> _described(List<FiatOffer> offers) => [
  for (final FiatOffer(:method, :quote, :relativeToBest) in offers)
    '${method.providerId}/${method.id} ${quote.cryptoAmount} $relativeToBest',
];

void main() {
  final btc = registryAssets['BTC'];
  late FakeFiatProvider a;
  late FakeFiatProvider b;
  late FiatOnrampRepository repository;

  Future<List<FiatOffer>> offersFor(String amount) =>
      repository.offers(fiat: eur, asset: btc, amount: dec(amount));

  setUp(() {
    a = FakeFiatProvider('a', rates: const {'card': '0.001', 'sepa': '0.002'});
    b = FakeFiatProvider('b', rates: const {'card': '0.0015'});
    repository = FiatOnrampRepository(providers: [a, b]);
    addTearDown(() => repository.dispose());
  });

  group('offers', () {
    test('price each payment method of each provider, best first, each '
        'compared with the best', () async {
      final offers = await offersFor('100');

      expect(_described(offers), [
        'a/sepa 0.2 0',
        'b/card 0.15 -0.25',
        'a/card 0.1 -0.5',
      ]);
      expect(offers.map((offer) => offer.isBest), [true, false, false]);
      expect(offers.map((offer) => offer.isEstimate), everyElement(isFalse));
      expect(
        offers.first.quote,
        FiatQuote(
          method: a.method('sepa'),
          fiat: eur,
          asset: btc,
          fiatAmount: dec('100'),
          cryptoAmount: dec('0.2'),
        ),
      );
      expect(a.callsTo('quote'), [
        'quote card EUR BTC 100',
        'quote sepa EUR BTC 100',
      ]);
    });

    test('list offers at equal prices in provider order', () async {
      a.rates = {'card': dec('0.001')};
      b.rates = {'card': dec('0.001')};

      expect(_described(await offersFor('100')), [
        'a/card 0.1 0',
        'b/card 0.1 0',
      ]);
    });

    test('leave out a method that cannot be priced', () async {
      a.failures['quote sepa'] = () => throw _belowMinimum;

      expect(_described(await offersFor('100')), [
        'b/card 0.15 0',
        'a/card 0.1 -0.333333333333333333',
      ]);
    });

    test('leave out a provider whose payment methods fail', () async {
      a.failures['paymentMethods'] = () => throw const FiatProviderUnavailable(
        providerId: 'a',
      );

      expect(_described(await offersFor('100')), ['b/card 0.15 0']);
    });

    test("leave out a provider's own fault and still give the others' "
        'offers', () async {
      a.failures['quote'] = () => throw StateError('broken');

      expect(_described(await offersFor('100')), ['b/card 0.15 0']);
    });

    test("turn a provider's own fault into its outage when nothing else is "
        'priced', () async {
      a.failures['quote'] = () => throw StateError('broken');
      repository = FiatOnrampRepository(providers: [a]);

      await expectLater(
        offersFor('100'),
        throwsA(const FiatProviderUnavailable(providerId: 'a')),
      );
    });

    test('when nothing is priced, give the most telling failure', () async {
      a.failures['quote'] = () => throw _belowMinimum;
      b.failures['paymentMethods'] = () => throw const FiatProviderUnavailable(
        providerId: 'b',
        statusCode: 503,
      );

      await expectLater(offersFor('10'), throwsA(_belowMinimum));
    });

    test('are none when no provider takes the currency', () async {
      a.fiats = [usd];
      b.fiats = [usd];

      expect(await offersFor('100'), isEmpty);
    });

    test('ask only the providers that sell the asset', () async {
      a.sells = {btc.id};
      b.sells = {registryAssets['ETH'].id};
      await repository.purchasableAssets([btc, registryAssets['ETH']]);

      expect(_described(await offersFor('100')), [
        'a/sepa 0.2 0',
        'a/card 0.1 -0.5',
      ]);
      expect(b.callsTo('paymentMethods'), isEmpty);
      expect(b.callsTo('quote'), isEmpty);
    });

    test('ask every provider before any was asked what it sells', () async {
      b.sells = {registryAssets['ETH'].id};

      await offersFor('100');

      expect(b.callsTo('paymentMethods'), ['paymentMethods EUR BTC']);
    });

    test('keep what each provider sells when another asset is looked up '
        'alone', () async {
      a.sells = {btc.id};
      b.sells = {registryAssets['ETH'].id};
      await repository.purchasableAssets([btc, registryAssets['ETH']]);
      await repository.purchasableAssets([registryAssets['ETH']]);

      expect(_described(await offersFor('100')), [
        'a/sepa 0.2 0',
        'a/card 0.1 -0.5',
      ]);
      expect(b.callsTo('paymentMethods'), isEmpty);
    });

    test('ask a provider about an asset it was not asked about', () async {
      b.sells = {registryAssets['ETH'].id};
      await repository.purchasableAssets([registryAssets['ETH']]);

      await offersFor('100');

      expect(b.callsTo('paymentMethods'), ['paymentMethods EUR BTC']);
    });
  });

  group('estimatedOffers', () {
    test('are null before any offers', () {
      expect(
        repository.estimatedOffers(fiat: eur, asset: btc, amount: dec('100')),
        isNull,
      );
    });

    test('are the last offers scaled to the amount, marked as '
        'estimates', () async {
      await offersFor('100');

      final estimate = repository.estimatedOffers(
        fiat: eur,
        asset: btc,
        amount: dec('250'),
      )!;

      expect(_described(estimate), [
        'a/sepa 0.5 0',
        'b/card 0.375 -0.25',
        'a/card 0.25 -0.5',
      ]);
      expect(estimate.map((offer) => offer.isEstimate), everyElement(isTrue));
      for (final offer in estimate) {
        expect(
          offer.quote.prices(fiat: eur, asset: btc.id, amount: dec('250')),
          isTrue,
        );
      }
    });

    test('are null for another currency, asset or no amount', () async {
      await offersFor('100');

      expect(
        repository.estimatedOffers(fiat: usd, asset: btc, amount: dec('100')),
        isNull,
      );
      expect(
        repository.estimatedOffers(
          fiat: eur,
          asset: registryAssets['ETH'],
          amount: dec('100'),
        ),
        isNull,
      );
      expect(
        repository.estimatedOffers(fiat: eur, asset: btc, amount: dec('0')),
        isNull,
      );
    });

    test('are null after offers came back empty', () async {
      await offersFor('100');
      a.fiats = [usd];
      b.fiats = [usd];
      await offersFor('100');

      expect(
        repository.estimatedOffers(fiat: eur, asset: btc, amount: dec('200')),
        isNull,
      );
    });
  });

  group('createCheckout', () {
    test("opens the order with the offer's provider and quote", () async {
      final offers = await offersFor('100');
      final fromB = offers.singleWhere(
        (offer) => offer.method.providerId == 'b',
      );

      final checkout = await repository.createCheckout(
        offer: fromB,
        address: _address,
      );

      expect(checkout.providerId, 'b');
      expect(b.checkouts.single.$1, fromB.quote);
      expect(b.checkouts.single.$2, _address);
      expect(a.checkouts, isEmpty);
    });

    test('refuses an estimate', () async {
      await offersFor('100');
      final estimate = repository.estimatedOffers(
        fiat: eur,
        asset: btc,
        amount: dec('200'),
      )!;

      expect(
        () => repository.createCheckout(
          offer: estimate.first,
          address: _address,
        ),
        throwsArgumentError,
      );
      expect([...a.checkouts, ...b.checkouts], isEmpty);
    });

    test("passes the provider's refusal on", () async {
      final offers = await offersFor('100');
      const refusal = FiatProviderRejected(
        providerId: 'a',
        message: 'Invalid wallet address',
      );
      a.failures['createCheckout'] = () => throw refusal;

      await expectLater(
        repository.createCheckout(offer: offers.first, address: _address),
        throwsA(refusal),
      );
    });

    test("turns a provider's own fault into its outage", () async {
      final offers = await offersFor('100');
      a.failures['createCheckout'] = () => throw StateError('broken');

      await expectLater(
        repository.createCheckout(offer: offers.first, address: _address),
        throwsA(const FiatProviderUnavailable(providerId: 'a')),
      );
    });

    test('is an outage for a provider it does not have', () {
      final offer = FiatOffer(
        quote: quoteOf(
          paymentMethod('card', providerId: 'gone', providerName: 'Gone'),
          asset: btc,
          fiatAmount: '100',
          crypto: '0.1',
        ),
      );

      expect(
        () => repository.createCheckout(offer: offer, address: _address),
        throwsA(const FiatProviderUnavailable(providerId: 'gone')),
      );
    });
  });

  group('orders', () {
    test("follows each order opened through the checkout's provider", () async {
      final offers = await offersFor('100');
      final fromB = offers.singleWhere(
        (offer) => offer.method.providerId == 'b',
      );

      final checkout = await repository.createCheckout(
        offer: fromB,
        address: _address,
      );

      final order = repository.orders.current.single;
      expect(order.id, checkout.orderId);
      expect(order.trackingRef, checkout.trackingRef);
      expect(b.watched, [order]);
      expect(a.watched, isEmpty);

      b.feeds.single.add(
        const FiatOrderStatusReported(FiatOrderStatus.success),
      );
      await pumpEventQueue();
      expect(repository.orders.current.single.status, FiatOrderStatus.success);
      expect(b.feeds.single.hasListener, isFalse);
    });

    test('records nothing when the checkout fails', () async {
      a.failures['createCheckout'] = () => throw StateError('broken');

      await expectLater(
        repository.createCheckout(
          offer: (await offersFor('100')).first,
          address: _address,
        ),
        throwsA(isA<FiatOnrampFailure>()),
      );
      expect(repository.orders.current, isEmpty);
    });

    test('stop being followed once the repository is disposed', () async {
      await repository.createCheckout(
        offer: (await offersFor('100')).first,
        address: _address,
      );
      expect(a.feeds.single.hasListener, isTrue);

      await repository.dispose();

      expect(a.feeds.single.hasListener, isFalse);
    });
  });
}
