import 'package:decimal/decimal.dart';
import 'package:equatable/equatable.dart';

/// The smallest and largest amounts a payment method takes, in the fiat
/// currency being paid.
class FiatLimit extends Equatable {
  /// Creates a limit from [min] to [max], both inclusive.
  const FiatLimit({required this.min, required this.max});

  /// The smallest amount.
  final Decimal min;

  /// The largest amount.
  final Decimal max;

  @override
  List<Object?> get props => [min, max];
}

/// One way to pay that a provider offers for a fiat currency, such as a card
/// or a bank transfer.
class FiatPaymentMethod extends Equatable {
  /// Creates a payment method of the provider [providerId], whose name the
  /// buyer sees as [providerName].
  const FiatPaymentMethod({
    required this.providerId,
    required this.providerName,
    required this.id,
    required this.name,
    this.limit,
  });

  /// The id of the provider that offers the method.
  final String providerId;

  /// The provider's name, shown to the buyer.
  final String providerName;

  /// The provider's id for the method, such as `credit_debit_card`.
  final String id;

  /// The provider's name for the method, such as `Card Payment`.
  final String name;

  /// The amounts the method takes, when the provider states them in the
  /// currency being paid.
  final FiatLimit? limit;

  @override
  List<Object?> get props => [providerId, providerName, id, name, limit];
}
