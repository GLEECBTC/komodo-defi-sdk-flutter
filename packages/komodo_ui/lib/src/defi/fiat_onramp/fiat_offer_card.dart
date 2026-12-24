import 'package:flutter/material.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_format.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// The provider of [offer], the ways it takes payment, and what the buyer
/// receives, fees included.
class FiatOfferCard extends StatelessWidget {
  /// Creates the card for [offer]. [methodNames] are the ways the provider
  /// takes payment for this purchase.
  const FiatOfferCard({
    required this.offer,
    this.methodNames = const [],
    this.logo,
    this.isUpdating = false,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// The offer shown.
  final FiatOffer offer;

  /// The provider's ways to pay, listed under its name.
  final List<String> methodNames;

  /// The provider's logo. Defaults to its initial.
  final Widget? logo;

  /// Whether a newer price is on its way, which dims this one.
  final bool isUpdating;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final strong = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final quote = offer.quote;
    final amount =
        '${formatCryptoAmount(quote.cryptoAmount)} '
        '${quote.asset.id.symbol.configSymbol}';
    final provider = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(offer.method.providerName, style: strong),
        if (methodNames.isNotEmpty)
          Text(
            methodNames.join(', '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
      ],
    );
    return FiatOnrampCard(
      child: AnimatedOpacity(
        opacity: isUpdating || offer.isEstimate ? 0.6 : 1,
        duration: const Duration(milliseconds: 150),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final logo =
                this.logo ??
                FiatProviderInitial(name: offer.method.providerName);
            // The amount sits beside the provider while it takes at most
            // half the card, and under it otherwise, as with large text on
            // a phone.
            final amountWidth = [
              _lineWidth(context, amount, strong),
              _lineWidth(context, strings.feesIncluded, muted),
            ].reduce((a, b) => a > b ? a : b);
            final beside = amountWidth <= constraints.maxWidth / 2;
            final price = Column(
              crossAxisAlignment: beside
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Text(amount, style: strong),
                Text(strings.feesIncluded, style: muted),
              ],
            );
            return Row(
              crossAxisAlignment: beside
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                logo,
                const SizedBox(width: 14),
                if (beside) ...[
                  Expanded(child: provider),
                  const SizedBox(width: 12),
                  price,
                ] else
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [provider, const SizedBox(height: 8), price],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// How wide [text] is on one line in [style], at the reader's text size.
double _lineWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The ways to pay for the purchase, best first, for the buyer to choose
/// from. Shown only when there is more than one.
class FiatOfferChoices extends StatelessWidget {
  /// Creates the choices among [offers].
  const FiatOfferChoices({
    required this.offers,
    required this.onSelected,
    this.selected,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// The offers, best first.
  final List<FiatOffer> offers;

  /// The offer chosen.
  final FiatOffer? selected;

  /// Called when the buyer chooses an offer.
  final ValueChanged<FiatOffer> onSelected;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    if (offers.length < 2) return const SizedBox.shrink();
    final providers = {for (final offer in offers) offer.method.providerId};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final offer in offers)
          ChoiceChip(
            label: Text(_label(offer, showProvider: providers.length > 1)),
            selected: offer.method == selected?.method,
            onSelected: (_) => onSelected(offer),
          ),
      ],
    );
  }

  String _label(FiatOffer offer, {required bool showProvider}) {
    final name = showProvider
        ? '${offer.method.providerName} · ${offer.method.name}'
        : offer.method.name;
    if (offer.isBest) return '$name · ${strings.bestOffer}';
    final below = fiatPercentBelowBest(offer);
    return below == null ? name : '$name ${strings.belowBest(below)}';
  }
}

/// A provider's initial in a circle, for a provider without a logo.
class FiatProviderInitial extends StatelessWidget {
  /// Creates the initial of [name].
  const FiatProviderInitial({required this.name, this.size = 40, super.key});

  /// The provider's name.
  final String name;

  /// The circle's diameter.
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}
