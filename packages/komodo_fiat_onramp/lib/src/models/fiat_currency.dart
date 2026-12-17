import 'package:equatable/equatable.dart';

/// A national currency that a provider accepts as payment.
///
/// Two currencies are equal when their [code]s are, so the same currency
/// listed by two providers under different names is offered once.
class FiatCurrency extends Equatable {
  /// Creates a currency with its ISO 4217 [code], such as `EUR`.
  const FiatCurrency({required this.code, required this.name});

  /// The ISO 4217 code, such as `EUR`.
  final String code;

  /// The provider's name for the currency, such as `Euro`.
  final String name;

  @override
  List<Object?> get props => [code];

  @override
  String toString() => code;
}
