import 'package:equatable/equatable.dart';

/// Why a provider gave no usable answer.
sealed class FiatOnrampFailure extends Equatable implements Exception {
  const FiatOnrampFailure({this.providerId});

  /// The provider that failed, when known.
  final String? providerId;
}

/// The provider can't be used right now: it is unreachable, its proxy
/// refused or failed, or it answered with something unusable.
///
/// Never carries the provider's or the proxy's wording, raw bodies or URLs.
final class FiatProviderUnavailable extends FiatOnrampFailure {
  /// Creates an outage of [providerId].
  const FiatProviderUnavailable({
    super.providerId,
    this.statusCode,
    this.credentialsRejected = false,
    this.providerCode,
  });

  /// The HTTP status of the reply, when there was one.
  final int? statusCode;

  /// The provider refused the credentials its proxy sends, so every request
  /// fails until the proxy has working keys. The provider's wording is about
  /// the integration, not the buyer, so it is never shown to them.
  final bool credentialsRejected;

  /// The provider's own code for the refusal, for logs and health checks.
  final String? providerCode;

  @override
  List<Object?> get props => [
    providerId,
    statusCode,
    credentialsRejected,
    providerCode,
  ];

  @override
  String toString() => credentialsRejected
      ? 'Fiat provider ${providerId ?? ''} is unavailable: it refused the '
            'proxy credentials (code $providerCode)'
      : 'Fiat provider ${providerId ?? ''} is unavailable';
}

/// The provider refused this request for a reason it gave, such as an amount
/// below its minimum or a region it doesn't serve.
final class FiatProviderRejected extends FiatOnrampFailure {
  /// Creates a refusal by [providerId] with the provider's [message].
  const FiatProviderRejected({
    required this.message,
    super.providerId,
    this.statusCode,
  });

  /// The provider's explanation, which is shown to the buyer.
  final String message;

  /// The HTTP status of the refusal.
  final int? statusCode;

  @override
  List<Object?> get props => [providerId, message, statusCode];

  @override
  String toString() => 'Fiat provider ${providerId ?? ''} refused the request';
}
