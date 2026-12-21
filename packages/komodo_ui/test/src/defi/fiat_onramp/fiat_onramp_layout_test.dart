import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/komodo_ui.dart';

import 'fiat_onramp_fakes.dart';

/// The form on a small phone, with the buyer's text size up to double.
void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('fits a 375-point screen at ${scale}x text, with full-size '
        'tap targets', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(375, 812);
      addTearDown(tester.view.reset);
      final repository = FiatOnrampRepository(providers: [FakeProvider()]);
      final bloc = FiatOnrampBloc(
        repository: repository,
        wallet: FakeWallet([btc, usdtTrc20]),
        preferences: FakePreferences(),
        initialAmount: '100',
        amountDebounce: Duration.zero,
      )..add(FiatOnrampStarted(signedIn: true, initialAsset: usdtTrc20.id));

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: FiatOnrampView(bloc: bloc, launcher: FakeLauncher()),
              ),
            ),
          ),
        ),
      );
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FiatAssetCard), findsOneWidget);
      for (final target in [
        find.byType(FiatAssetCard),
        find.byType(FilledButton),
      ]) {
        expect(
          tester.getSize(target).height,
          greaterThanOrEqualTo(48),
          reason: '$target',
        );
      }

      await tester.pumpWidget(const SizedBox());
      var closed = false;
      unawaited(
        bloc
            .close()
            .then((_) => repository.dispose())
            .then((_) => closed = true),
      );
      for (var i = 0; i < 10 && !closed; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }
      expect(closed, isTrue, reason: 'the bloc and the repository close');
    });
  }
}
