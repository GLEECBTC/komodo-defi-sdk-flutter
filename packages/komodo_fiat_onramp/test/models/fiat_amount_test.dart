import 'package:decimal/decimal.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:test/test.dart';

Decimal _d(String value) => Decimal.parse(value);

void main() {
  group('parseFiatAmount', () {
    test('reads whole and decimal amounts', () {
      expect(parseFiatAmount('100'), _d('100'));
      expect(parseFiatAmount('100.5'), _d('100.5'));
      expect(parseFiatAmount('0.01'), _d('0.01'));
    });

    test('reads a decimal comma as a decimal point', () {
      expect(parseFiatAmount('100,50'), _d('100.5'));
    });

    test('reads a trailing separator as a whole amount', () {
      expect(parseFiatAmount('12.'), _d('12'));
      expect(parseFiatAmount('12,'), _d('12'));
    });

    test('ignores spaces around the amount', () {
      expect(parseFiatAmount('  100.5 '), _d('100.5'));
      expect(parseFiatAmount('\t42\n'), _d('42'));
    });

    test('takes up to 2 decimals', () {
      expect(parseFiatAmount('1.12'), _d('1.12'));
      expect(parseFiatAmount('999999999,99'), _d('999999999.99'));
    });

    test('takes up to 9 whole digits, as the proxy contract does', () {
      expect(parseFiatAmount('999999999'), _d('999999999'));
    });

    for (final text in [
      '1,000.00',
      '1.000,00',
      '1 000',
      '1..2',
      '-5',
      '+5',
      '1e3',
      'abc',
      '12abc',
      '',
      '   ',
      '1.123',
      '1.123456789',
      '1000000000',
    ]) {
      test('rejects "$text"', () => expect(parseFiatAmount(text), isNull));
    }
  });

  group('FiatAmountError.of', () {
    final limit = FiatLimit(min: _d('30'), max: _d('3000'));

    test('is null while nothing is typed', () {
      expect(FiatAmountError.of('', limit), isNull);
      expect(FiatAmountError.of('   ', limit), isNull);
    });

    test('is invalid for text that is not an amount', () {
      expect(FiatAmountError.of('abc', limit), FiatAmountError.invalid);
      expect(FiatAmountError.of('-5', null), FiatAmountError.invalid);
      expect(FiatAmountError.of('1,000.00', null), FiatAmountError.invalid);
    });

    test('is invalid for zero', () {
      expect(FiatAmountError.of('0', limit), FiatAmountError.invalid);
      expect(FiatAmountError.of('0.00', null), FiatAmountError.invalid);
    });

    test('is belowMinimum under the limit', () {
      expect(FiatAmountError.of('29.99', limit), FiatAmountError.belowMinimum);
    });

    test('is aboveMaximum over the limit', () {
      expect(
        FiatAmountError.of('3000.01', limit),
        FiatAmountError.aboveMaximum,
      );
    });

    test('takes both ends of the limit', () {
      expect(FiatAmountError.of('30', limit), isNull);
      expect(FiatAmountError.of('3000,00', limit), isNull);
    });

    test('is null for any positive amount when there is no limit', () {
      expect(FiatAmountError.of('0.01', null), isNull);
      expect(FiatAmountError.of('999999', null), isNull);
    });
  });
}
