import 'package:komodo_fiat_onramp/src/models/fiat_checkout.dart';
import 'package:logging/logging.dart';

/// The order status for a Transak order [status].
///
/// An unknown status counts as in progress, so that only a status Transak
/// names as an end tells the buyer their order ended.
FiatOrderStatus transakOrderStatus(String status) {
  switch (status.toUpperCase()) {
    case 'AWAITING_PAYMENT_FROM_USER':
      return FiatOrderStatus.pendingPayment;
    case 'PAYMENT_DONE_MARKED_BY_USER':
    case 'PROCESSING':
    case 'PENDING_DELIVERY_FROM_TRANSAK':
    case 'ON_HOLD_PENDING_DELIVERY_FROM_TRANSAK':
      return FiatOrderStatus.inProgress;
    case 'COMPLETED':
      return FiatOrderStatus.success;
    case 'CANCELLED':
    case 'FAILED':
    case 'REFUNDED':
    case 'EXPIRED':
      return FiatOrderStatus.failed;
    default:
      Logger('TransakOrderStatus').warning('Unknown Transak status $status');
      return FiatOrderStatus.inProgress;
  }
}
