import 'package:flutter/material.dart';

/// The rounded surface the on-ramp's sections sit on, tappable when
/// [onPressed] is set.
class FiatOnrampCard extends StatelessWidget {
  /// Creates a card around [child].
  const FiatOnrampCard({
    required this.child,
    this.onPressed,
    this.color,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  /// The card's content.
  final Widget child;

  /// Called when the card is tapped.
  final VoidCallback? onPressed;

  /// The fill. Defaults to the lowest surface container.
  final Color? color;

  /// The space around [child].
  final EdgeInsetsGeometry padding;

  /// The cards' corner radius.
  static const radius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Theme.of(context).colorScheme.surfaceContainerLowest,
    borderRadius: radius,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onPressed,
      child: Padding(padding: padding, child: child),
    ),
  );
}
