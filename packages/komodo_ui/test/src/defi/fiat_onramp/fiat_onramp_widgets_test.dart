import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/komodo_ui.dart';

import 'fiat_onramp_fakes.dart';

void main() {
  group('FiatAmountField', () {
    testWidgets('shows the currency and reports what is typed', (tester) async {
      final typed = <String>[];
      var currencyPressed = 0;
      await tester.pumpWidget(
        testApp(
          FiatAmountField(
            text: '100',
            currency: eur,
            onChanged: typed.add,
            onCurrencyPressed: () => currencyPressed++,
            errorText: 'The minimum is €20',
          ),
        ),
      );

      expect(find.text('€'), findsOneWidget);
      expect(find.text('EUR'), findsOneWidget);
      expect(find.text('The minimum is €20'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '250');
      expect(typed, ['250']);

      await tester.tap(find.text('EUR'));
      expect(currencyPressed, 1);
    });

    testWidgets('keeps letters out of the amount', (tester) async {
      final typed = <String>[];
      await tester.pumpWidget(
        testApp(FiatAmountField(text: '', currency: eur, onChanged: typed.add)),
      );

      await tester.enterText(find.byType(TextField), '12a,5');

      expect(typed, ['12,5']);
    });

    testWidgets('follows the text it is given', (tester) async {
      Widget field(String text) => testApp(
        FiatAmountField(text: text, currency: eur, onChanged: (_) {}),
      );
      await tester.pumpWidget(field('100'));
      await tester.pumpWidget(field('75'));

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '75',
      );
    });
  });

  group('FiatOfferCard', () {
    testWidgets('shows the provider, its ways to pay and what the buyer gets', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(
          FiatOfferCard(
            offer: offer(asset: usdtTrc20),
            methodNames: const ['Card', 'Bank transfer'],
          ),
        ),
      );

      expect(find.text(FakeProvider.providerName), findsOneWidget);
      expect(find.text('Card, Bank transfer'), findsOneWidget);
      expect(find.text('97.90 USDT'), findsOneWidget);
      expect(find.text('fees included'), findsOneWidget);
      expect(find.text('F'), findsOneWidget, reason: 'the default logo');
    });

    testWidgets("uses the host's logo when given one", (tester) async {
      await tester.pumpWidget(
        testApp(
          FiatOfferCard(offer: offer(), logo: const Icon(Icons.payments)),
        ),
      );

      expect(find.byIcon(Icons.payments), findsOneWidget);
      expect(find.byType(FiatProviderInitial), findsNothing);
    });

    // The test font draws every character one em wide: '97.90 USDT' is
    // 160 points across at 1x and 320 at 2x.
    Future<(Rect, Rect)> layOut(
      WidgetTester tester, {
      required double width,
      required double scale,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: FiatOfferCard(offer: offer(asset: usdtTrc20)),
                ),
              ),
            ),
          ),
        ),
      );
      return (
        tester.getRect(find.text(FakeProvider.providerName)),
        tester.getRect(find.text('97.90 USDT')),
      );
    }

    testWidgets('puts the amount beside the provider while it takes at most '
        'half the card', (tester) async {
      final (provider, price) = await layOut(tester, width: 600, scale: 1);

      expect(price.top, lessThan(provider.bottom));
      expect(price.left, greaterThan(provider.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('puts the amount under the provider when it would take more '
        'than half the card', (tester) async {
      final (provider, price) = await layOut(tester, width: 375, scale: 2);

      expect(price.top, greaterThanOrEqualTo(provider.bottom));
      expect(price.left, provider.left);
      expect(tester.takeException(), isNull);
    });
  });

  group('FiatOfferChoices', () {
    final best = offer(paidWith: method('bank'), relativeToBest: dec('0'));
    final card = offer(paidWith: method('card'), relativeToBest: dec('-0.012'));

    testWidgets('marks the best offer and how far below it the others are', (
      tester,
    ) async {
      FiatOffer? chosen;
      await tester.pumpWidget(
        testApp(
          FiatOfferChoices(
            offers: [best, card],
            selected: best,
            onSelected: (offer) => chosen = offer,
          ),
        ),
      );

      expect(find.text('bank · Best offer'), findsOneWidget);
      expect(find.text('card -1.2%'), findsOneWidget);

      await tester.tap(find.text('card -1.2%'));
      expect(chosen, card);
    });

    testWidgets('shows nothing when there is no choice', (tester) async {
      await tester.pumpWidget(
        testApp(
          FiatOfferChoices(offers: [best], selected: best, onSelected: (_) {}),
        ),
      );

      expect(find.byType(ChoiceChip), findsNothing);
    });
  });

  group('FiatContinueButton', () {
    testWidgets('names the provider once one has priced the purchase', (
      tester,
    ) async {
      var pressed = 0;
      await tester.pumpWidget(
        testApp(
          FiatContinueButton(
            providerName: FakeProvider.providerName,
            onPressed: () => pressed++,
          ),
        ),
      );

      await tester.tap(find.text('Continue with FakePay'));
      expect(pressed, 1);
      expect(find.byIcon(Icons.open_in_new), findsOneWidget);
    });

    testWidgets('is disabled while it has nothing to do', (tester) async {
      await tester.pumpWidget(
        testApp(const FiatContinueButton(onPressed: null)),
      );

      expect(find.text('Continue'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    });

    testWidgets('shows progress, and takes no taps, while submitting', (
      tester,
    ) async {
      var pressed = 0;
      await tester.pumpWidget(
        testApp(
          FiatContinueButton(
            providerName: FakeProvider.providerName,
            isSubmitting: true,
            onPressed: () => pressed++,
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      expect(pressed, 0);
    });
  });

  group('FiatOrderPanel', () {
    const strings = FiatOnrampStrings();
    final opened = FiatOrder.opened(
      FiatCheckout(
        providerId: FakeProvider.providerId,
        providerName: FakeProvider.providerName,
        orderId: 'order-1',
        url: FakeProvider.checkoutUrl,
        trackingRef: 'feed-1',
      ),
      DateTime.utc(2026, 12, 21),
    );

    FiatOrder at(FiatOrderStatus status) =>
        opened.reported(status, opened.createdAt);

    Future<void> show(
      WidgetTester tester,
      FiatOrder order, {
      VoidCallback? onOpenCheckout,
    }) => tester.pumpWidget(
      testApp(
        FiatOrderPanel(
          order: order,
          onBuyAgain: () {},
          onOpenCheckout: onOpenCheckout,
        ),
      ),
    );

    testWidgets('says where to finish, then how the order goes', (
      tester,
    ) async {
      await show(tester, opened);
      expect(find.text(strings.orderOpened('FakePay')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await show(tester, at(FiatOrderStatus.pendingPayment));
      expect(find.text(strings.orderPendingPayment), findsOneWidget);

      await show(tester, at(FiatOrderStatus.inProgress));
      expect(find.text(strings.orderInProgress), findsOneWidget);

      await show(tester, at(FiatOrderStatus.success));
      expect(find.text(strings.orderSucceeded), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text(strings.orderNotTracked('FakePay')), findsNothing);

      await show(tester, at(FiatOrderStatus.failed));
      expect(find.text(strings.orderFailed), findsOneWidget);
    });

    testWidgets('says when the status shown may be out of date', (
      tester,
    ) async {
      final interrupted = at(FiatOrderStatus.pendingPayment)
          .followed(FiatOrderTracking.interrupted);
      await show(tester, interrupted);
      expect(find.text(strings.orderReconnecting('FakePay')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Back online, a change made while it was away may still be missing.
      await show(tester, interrupted.followed(FiatOrderTracking.live));
      expect(find.text(strings.orderMayBeOutOfDate('FakePay')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await show(
        tester,
        at(FiatOrderStatus.inProgress).followed(FiatOrderTracking.stopped),
      );
      expect(find.text(strings.orderNotTracked('FakePay')), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('does not send the buyer to a checkout nobody follows', (
      tester,
    ) async {
      await show(tester, opened.followed(FiatOrderTracking.stopped));

      expect(find.text(strings.orderUnconfirmed('FakePay')), findsOneWidget);
      expect(find.text(strings.orderOpened('FakePay')), findsNothing);
      expect(find.text(strings.orderNotTracked('FakePay')), findsOneWidget);
    });

    testWidgets('offers the checkout again until the provider has the '
        'payment', (tester) async {
      var opens = 0;
      void open() => opens++;

      await show(tester, opened, onOpenCheckout: open);
      await tester.tap(find.text(strings.openCheckout));
      expect(opens, 1);

      await show(
        tester,
        at(FiatOrderStatus.pendingPayment),
        onOpenCheckout: open,
      );
      expect(find.text(strings.openCheckout), findsOneWidget);

      await show(tester, at(FiatOrderStatus.inProgress), onOpenCheckout: open);
      expect(find.text(strings.openCheckout), findsNothing);

      await show(tester, opened);
      expect(find.text(strings.openCheckout), findsNothing);
    });
  });

  testWidgets('FiatPartnerNotice names the provider', (tester) async {
    await tester.pumpWidget(
      testApp(const FiatPartnerNotice(provider: FakeProvider.providerName)),
    );

    expect(find.textContaining("You'll finish with FakePay"), findsOneWidget);
  });

  testWidgets('FiatAssetCard names the token with its network', (tester) async {
    await tester.pumpWidget(testApp(FiatAssetCard(asset: usdtTrc20)));

    expect(find.text('USDT on TRON'), findsOneWidget);
    expect(find.text('Goes straight to this wallet'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
  });

  group('pickers', () {
    testWidgets('find a currency by its name and return it', (tester) async {
      FiatCurrency? picked;
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showFiatCurrencyPicker(
                context: context,
                currencies: const [eur, usd],
              ),
              child: const Text('pick'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await settle(tester);

      await tester.enterText(find.byType(TextField), 'dollar');
      await tester.pump();
      expect(find.text('EUR'), findsNothing);

      await tester.tap(find.text('USD'));
      await settle(tester);
      expect(picked, usd);
    });

    testWidgets('list assets by title, with their ids to tell them apart', (
      tester,
    ) async {
      Asset? picked;
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showFiatAssetPicker(
                context: context,
                assets: [btc, usdtTrc20],
              ),
              child: const Text('pick'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await settle(tester);

      expect(find.text('USDT-TRC20'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'tron');
      await tester.pump();
      expect(find.text('BTC'), findsNothing);

      await tester.tap(find.text('USDT on TRON'));
      await settle(tester);
      expect(picked, usdtTrc20);
    });
  });
}
