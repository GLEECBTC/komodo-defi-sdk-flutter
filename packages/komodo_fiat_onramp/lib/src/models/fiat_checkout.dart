import 'package:equatable/equatable.dart';

/// A provider's checkout page for one order.
class FiatCheckout extends Equatable {
  /// Creates the checkout [url] for the order [orderId] at [providerId].
  const FiatCheckout({
    required this.providerId,
    required this.providerName,
    required this.orderId,
    required this.url,
  });

  /// The id of the provider that runs the checkout.
  final String providerId;

  /// The provider's name, for telling the buyer where they finish.
  final String providerName;

  /// The id the order was created with, which the provider reports it by.
  final String orderId;

  /// The checkout page. Providers issue it for one use, and it expires
  /// within minutes, so it is opened at once and never stored.
  final Uri url;

  @override
  List<Object?> get props => [providerId, providerName, orderId, url];

  // The URL carries a session that opens the order, so it stays out of logs.
  @override
  String toString() => 'FiatCheckout($providerId)';
}

/// Where an order stands, as its provider reports it.
enum FiatOrderStatus {
  /// The provider waits for the buyer to pay.
  pendingPayment,

  /// The payment is being processed or the crypto is on its way.
  inProgress,

  /// The provider has sent the crypto.
  success,

  /// The order ended without a purchase: it failed, expired, was cancelled
  /// or was refunded.
  failed;

  /// Whether the order has ended.
  bool get isFinal => this == success || this == failed;
}
