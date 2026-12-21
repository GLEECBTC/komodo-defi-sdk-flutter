import 'package:equatable/equatable.dart';
import 'package:komodo_fiat_onramp/src/models/fiat_order.dart';

/// What a provider's feed of an order reports: see
/// `FiatOnrampProvider.watchOrder`.
sealed class FiatOrderUpdate extends Equatable {
  const FiatOrderUpdate();
}

/// The feed is open: the provider reports the order's changes from now on.
final class FiatOrderFeedOpened extends FiatOrderUpdate {
  /// Reports the feed open.
  const FiatOrderFeedOpened();

  @override
  List<Object?> get props => const [];
}

/// The provider reported the order at [status].
final class FiatOrderStatusReported extends FiatOrderUpdate {
  /// Reports [status].
  const FiatOrderStatusReported(this.status);

  /// The order's status.
  final FiatOrderStatus status;

  @override
  List<Object?> get props => [status];
}

/// The provider refused an order's feed, and reopening it won't help.
final class FiatOrderFeedRefused implements Exception {
  /// Creates the refusal, for the [reason] given.
  const FiatOrderFeedRefused(this.reason);

  /// Why the feed was refused, for the logs.
  final String reason;

  @override
  String toString() => 'FiatOrderFeedRefused: $reason';
}
