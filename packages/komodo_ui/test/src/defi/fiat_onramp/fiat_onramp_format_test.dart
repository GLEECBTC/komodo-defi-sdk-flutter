import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/komodo_ui.dart';

import 'fiat_onramp_fakes.dart';

void main() {
  const strings = FiatOnrampStrings();

  group('fiat amounts', () {
    test('use the currency symbol, or the code when it has none', () {
      expect(fiatSymbol('EUR'), '€');
      expect(fiatSymbol('USD'), r'$');
      expect(fiatSymbol('XTS'), isNotEmpty);
    });

    test('show cents only when the amount has them', () {
      expect(formatFiatAmount(dec('100'), 'EUR'), '€100');
      expect(formatFiatAmount(dec('99.5'), 'EUR'), '€99.50');
      expect(formatFiatAmount(dec('1250'), 'USD'), r'$1,250');
    });
  });

  test('crypto amounts suit their size', () {
    expect(formatCryptoAmount(dec('97.9')), '97.90');
    expect(formatCryptoAmount(dec('1250.123456')), '1,250.1235');
    expect(formatCryptoAmount(dec('0.0010234')), '0.0010234');
  });

  test('an offer below the best shows how far below, as a percentage', () {
    expect(fiatPercentBelowBest(offer(relativeToBest: dec('-0.012'))), '1.2');
    expect(fiatPercentBelowBest(offer(relativeToBest: dec('0'))), isNull);
    expect(fiatPercentBelowBest(offer()), isNull);
  });

  group('asset titles', () {
    test('name a token with its network', () {
      expect(fiatAssetTitle(usdtTrc20, strings), 'USDT on TRON');
    });

    test("use a coin's own name", () {
      expect(fiatAssetTitle(btc, strings), btc.id.displayName);
    });
  });

  group('failure messages', () {
    test("show the provider's own reason for a rejection", () {
      expect(
        fiatFailureMessage(
          const FiatProviderRejected(message: 'Not in your region'),
          strings,
        ),
        'Not in your region',
      );
    });

    test('tell refused credentials apart from an outage', () {
      expect(
        fiatFailureMessage(
          const FiatProviderUnavailable(credentialsRejected: true),
          strings,
        ),
        strings.temporarilyUnavailable,
      );
      expect(
        fiatFailureMessage(const FiatProviderUnavailable(), strings),
        strings.unavailable,
      );
      expect(fiatFailureMessage(null, strings), strings.unavailable);
    });
  });

  group('amount errors', () {
    final limited = method(
      'card',
      limit: FiatLimit(min: dec('20'), max: dec('1000')),
    );
    FiatOnrampState stateWith(String amount) => FiatOnrampState(
      amountText: amount,
      fiat: eur,
      selectedOffer: offer(paidWith: limited),
    );

    test("name the payment method's limits in the fiat currency", () {
      expect(
        fiatAmountErrorText(stateWith('5'), strings),
        'The minimum is €20',
      );
      expect(
        fiatAmountErrorText(stateWith('5000'), strings),
        'The maximum is €1,000',
      );
    });

    test('ask for an amount when the text is not one', () {
      expect(
        fiatAmountErrorText(stateWith('1.2.3'), strings),
        strings.amountInvalid,
      );
    });

    test('are null for an amount within the limits', () {
      expect(fiatAmountErrorText(stateWith('100'), strings), isNull);
    });
  });
}
