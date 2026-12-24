import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_fiat_onramp/src/transak/transak_order_status.dart';
import 'package:test/test.dart';

void main() {
  group('transakOrderStatus', () {
    const statuses = {
      'AWAITING_PAYMENT_FROM_USER': FiatOrderStatus.pendingPayment,
      'PAYMENT_DONE_MARKED_BY_USER': FiatOrderStatus.inProgress,
      'PROCESSING': FiatOrderStatus.inProgress,
      'PENDING_DELIVERY_FROM_TRANSAK': FiatOrderStatus.inProgress,
      'ON_HOLD_PENDING_DELIVERY_FROM_TRANSAK': FiatOrderStatus.inProgress,
      'COMPLETED': FiatOrderStatus.success,
      'CANCELLED': FiatOrderStatus.failed,
      'FAILED': FiatOrderStatus.failed,
      'REFUNDED': FiatOrderStatus.failed,
      'EXPIRED': FiatOrderStatus.failed,
    };

    for (final MapEntry(key: status, value: expected) in statuses.entries) {
      test('maps $status to ${expected.name} in any letter case', () {
        expect(transakOrderStatus(status), expected);
        expect(transakOrderStatus(status.toLowerCase()), expected);
        final mixed = status[0] + status.substring(1).toLowerCase();
        expect(transakOrderStatus(mixed), expected);
      });
    }

    test('counts an unknown status as in progress', () {
      expect(transakOrderStatus('SOMETHING_NEW'), FiatOrderStatus.inProgress);
      expect(transakOrderStatus(''), FiatOrderStatus.inProgress);
    });
  });

  group('FiatOrderStatus.isFinal', () {
    test('is true only for success and failed', () {
      expect(FiatOrderStatus.success.isFinal, isTrue);
      expect(FiatOrderStatus.failed.isFinal, isTrue);
      expect(FiatOrderStatus.pendingPayment.isFinal, isFalse);
      expect(FiatOrderStatus.inProgress.isFinal, isFalse);
    });
  });
}
