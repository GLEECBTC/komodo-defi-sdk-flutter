import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/komodo_ui.dart';

import 'fiat_onramp_fakes.dart';

void main() {
  const strings = FiatOnrampStrings();
  late FakeProvider provider;
  late FakeLauncher launcher;
  late FiatOnrampRepository repository;

  setUp(() {
    provider = FakeProvider();
    launcher = FakeLauncher();
  });

  Future<FiatOnrampBloc> showView(
    WidgetTester tester, {
    bool signedIn = true,
    FiatSubmitWrapper? submitWrapper,
  }) async {
    repository = FiatOnrampRepository(providers: [provider]);
    final bloc = FiatOnrampBloc(
      repository: repository,
      wallet: FakeWallet([btc, usdtTrc20]),
      preferences: FakePreferences(),
      initialAmount: '100',
      amountDebounce: Duration.zero,
    )..add(FiatOnrampStarted(signedIn: signedIn));
    await tester.pumpWidget(
      testApp(
        FiatOnrampView(
          bloc: bloc,
          launcher: launcher,
          submitWrapper: submitWrapper,
        ),
      ),
    );
    await settle(tester);
    return bloc;
  }

  // Part of closing a bloc runs on the real event loop, which a widget test
  // reaches only through runAsync, and a tear-down runs after the test stops
  // driving time: each test closes its bloc and its repository at its end,
  // yielding until done.
  Future<void> closeView(WidgetTester tester, FiatOnrampBloc bloc) async {
    await tester.pumpWidget(const SizedBox());
    var closed = false;
    unawaited(
      bloc.close().then((_) => repository.dispose()).then((_) => closed = true),
    );
    for (var i = 0; i < 10 && !closed; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect(closed, isTrue, reason: 'the bloc and the repository close');
  }

  // The form is taller than the test window: scroll to what is tapped.
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
  }

  Finder continueButton() => find.text('Continue with FakePay');

  testWidgets('shows the best offer for the amount, ready to continue', (
    tester,
  ) async {
    final bloc = await showView(tester);

    expect(find.text(r'$'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
    expect(find.text(fiatAssetTitle(btc, strings)), findsOneWidget);
    expect(find.text('You get about 99.00 BTC'), findsOneWidget);
    expect(find.text('bank · Best offer'), findsOneWidget);
    expect(find.textContaining("You'll finish with FakePay"), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await closeView(tester, bloc);
  });

  testWidgets('prepares the tab on the tap, then opens the checkout', (
    tester,
  ) async {
    final gate = Completer<void>();
    provider.checkoutGate = gate.future;
    final bloc = await showView(tester);

    await tapVisible(tester, continueButton());
    await settle(tester);
    expect(launcher.calls, ['prepare'], reason: 'before the checkout exists');

    gate.complete();
    await settle(tester);
    expect(launcher.calls, ['prepare', 'open ${FakeProvider.checkoutUrl}']);
    final (quote, address) = provider.checkouts.single;
    expect(quote.method.id, 'bank');
    expect(address, 'address-of-BTC');
    expect(find.text(strings.orderOpened('FakePay')), findsOneWidget);
    await closeView(tester, bloc);
  });

  testWidgets('closes the prepared tab and says why when checkout fails', (
    tester,
  ) async {
    provider.checkoutError = const FiatProviderRejected(
      message: 'Not available in your region',
    );
    final bloc = await showView(tester);

    await tapVisible(tester, continueButton());
    await settle(tester);

    expect(launcher.calls, ['prepare', 'cancel']);
    expect(find.text('Not available in your region'), findsOneWidget);
    expect(continueButton(), findsOneWidget, reason: 'the form stays');
    await closeView(tester, bloc);
  });

  testWidgets('opens the checkout again until the payment arrives', (
    tester,
  ) async {
    final bloc = await showView(tester);
    await tapVisible(tester, continueButton());
    await settle(tester);
    final open = 'open ${FakeProvider.checkoutUrl}';
    expect(launcher.calls, ['prepare', open]);

    await tapVisible(tester, find.text(strings.openCheckout));
    await settle(tester);
    expect(launcher.calls, ['prepare', open, open]);

    provider.report(FiatOrderStatus.pendingPayment);
    await settle(tester);
    expect(find.text(strings.openCheckout), findsOneWidget);

    provider.report(FiatOrderStatus.inProgress);
    await settle(tester);
    expect(find.text(strings.openCheckout), findsNothing);
    await closeView(tester, bloc);
  });

  testWidgets('follows the order, then starts over', (tester) async {
    final bloc = await showView(tester);
    await tapVisible(tester, continueButton());
    await settle(tester);

    provider.report(FiatOrderStatus.inProgress);
    await settle(tester);
    expect(find.text(strings.orderInProgress), findsOneWidget);

    provider.report(FiatOrderStatus.success);
    await settle(tester);
    expect(find.text(strings.orderSucceeded), findsOneWidget);

    await tapVisible(tester, find.text(strings.buyAgain));
    await settle(tester);
    expect(continueButton(), findsOneWidget);
    await closeView(tester, bloc);
  });

  testWidgets('reprices as the buyer types, and refuses what is no amount', (
    tester,
  ) async {
    final bloc = await showView(tester);

    await tester.enterText(find.byType(TextField), '200');
    await settle(tester);
    expect(find.text('You get about 198.00 BTC'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '2..0');
    await settle(tester);
    expect(find.text(strings.amountInvalid), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await closeView(tester, bloc);
  });

  testWidgets('changes the asset and the currency with the pickers', (
    tester,
  ) async {
    final bloc = await showView(tester);

    await tapVisible(tester, find.text(fiatAssetTitle(btc, strings)));
    await settle(tester);
    await tapVisible(tester, find.text('USDT on TRON'));
    await settle(tester);
    expect(find.text('You get about 99.00 USDT'), findsOneWidget);

    await tapVisible(tester, find.text('USD'));
    await settle(tester);
    await tapVisible(tester, find.text('EUR'));
    await settle(tester);
    expect(find.text('€'), findsOneWidget);
    await closeView(tester, bloc);
  });

  testWidgets('offers a retry when the catalogue fails', (tester) async {
    provider.catalogueError = const FiatProviderUnavailable(
      providerId: FakeProvider.providerId,
    );
    final bloc = await showView(tester);
    expect(find.text(strings.unavailable), findsOneWidget);

    provider.catalogueError = null;
    await tapVisible(tester, find.text(strings.retry));
    await settle(tester);
    expect(continueButton(), findsOneWidget);
    await closeView(tester, bloc);
  });

  testWidgets('lets the host wrap the button, for example to sign in', (
    tester,
  ) async {
    final bloc = await showView(
      tester,
      signedIn: false,
      submitWrapper: (context, button) => const Text('Connect a wallet'),
    );

    expect(find.text('Connect a wallet'), findsOneWidget);
    expect(continueButton(), findsNothing);
    await closeView(tester, bloc);
  });
}
