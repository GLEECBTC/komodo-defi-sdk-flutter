import 'package:equatable/equatable.dart';

/// A provider's checkout page for one order.
class FiatCheckout extends Equatable {
  /// Creates the checkout [url] for the order [orderId] at [providerId].
  const FiatCheckout({
    required this.providerId,
    required this.providerName,
    required this.orderId,
    required this.url,
    required this.trackingRef,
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

  /// The provider's reference for following the order, kept with it so that
  /// following resumes after a restart. Unlike [url] it opens nothing, but
  /// it reads the order's details, so it stays out of logs too.
  final String trackingRef;

  @override
  List<Object?> get props => [
    providerId,
    providerName,
    orderId,
    url,
    trackingRef,
  ];

  // The URL carries a session that opens the order, so it stays out of logs.
  @override
  String toString() => 'FiatCheckout($providerId)';
}
