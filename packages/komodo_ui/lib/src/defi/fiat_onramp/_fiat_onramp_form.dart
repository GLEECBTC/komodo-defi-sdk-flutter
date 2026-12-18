import 'package:flutter/material.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/core/inputs/address_select_input.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_amount_field.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_asset_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_continue_button.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_offer_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_failure_view.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_format.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_partner_notice.dart';

/// Builds a provider's logo, or returns null for its initial.
typedef FiatProviderLogoBuilder = Widget? Function(
  BuildContext context,
  String providerId,
);

/// Wraps the continue button, for example to ask the buyer to sign in.
typedef FiatSubmitWrapper = Widget Function(
  BuildContext context,
  Widget button,
);

/// The purchase form, once the currencies and assets have loaded.
class FiatOnrampForm extends StatelessWidget {
  /// Creates the form for [state].
  const FiatOnrampForm({
    required this.state,
    required this.strings,
    required this.onAmountChanged,
    required this.onOfferSelected,
    required this.onAddressSelected,
    required this.onRetry,
    required this.onSubmit,
    this.onCurrencyPressed,
    this.onAssetPressed,
    this.providerLogoBuilder,
    this.submitWrapper,
    super.key,
  });

  /// The purchase shown.
  final FiatOnrampState state;

  /// The texts shown.
  final FiatOnrampStrings strings;

  /// Called with the amount as the buyer types.
  final ValueChanged<String> onAmountChanged;

  /// Called when the buyer chooses an offer.
  final ValueChanged<FiatOffer> onOfferSelected;

  /// Called when the buyer chooses a receive address.
  final ValueChanged<PubkeyInfo> onAddressSelected;

  /// Called to retry what failed.
  final VoidCallback onRetry;

  /// Called to continue to the provider.
  final VoidCallback onSubmit;

  /// Called to change the currency, when there is a choice.
  final VoidCallback? onCurrencyPressed;

  /// Called to change the asset, when there is a choice.
  final VoidCallback? onAssetPressed;

  /// Builds a provider's logo.
  final FiatProviderLogoBuilder? providerLogoBuilder;

  /// Wraps the continue button.
  final FiatSubmitWrapper? submitWrapper;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final asset = state.asset;
    final provider = state.selectedOffer?.method.providerName;
    final checkoutFailure = state.checkoutFailure;
    final button = FiatContinueButton(
      onPressed: state.canSubmit ? onSubmit : null,
      providerName: provider,
      isSubmitting: state.submitting,
      strings: strings,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FiatAmountField(
          text: state.amountText,
          currency: state.fiat,
          onChanged: onAmountChanged,
          onCurrencyPressed: onCurrencyPressed,
          errorText: fiatAmountErrorText(state, strings),
          strings: strings,
        ),
        _ReceiveLine(state: state, strings: strings),
        if (asset != null) ...[
          const SizedBox(height: 16),
          FiatAssetCard(
            asset: asset,
            onPressed: onAssetPressed,
            strings: strings,
          ),
        ],
        _AddressSection(
          state: state,
          strings: strings,
          onSelected: onAddressSelected,
          onRetry: onRetry,
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Text(
            strings.providerSection,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
            ),
          ),
        ),
        _OffersSection(
          state: state,
          strings: strings,
          onSelected: onOfferSelected,
          onRetry: onRetry,
          logoBuilder: providerLogoBuilder,
        ),
        if (provider != null) ...[
          const SizedBox(height: 16),
          FiatPartnerNotice(provider: provider, strings: strings),
        ],
        if (checkoutFailure != null) ...[
          const SizedBox(height: 16),
          FiatOnrampFailureView(
            message: fiatFailureMessage(checkoutFailure, strings),
            strings: strings,
          ),
        ],
        const SizedBox(height: 20),
        submitWrapper?.call(context, button) ?? button,
        const SizedBox(height: 12),
        Text(
          strings.notAvailableEverywhere,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ReceiveLine extends StatelessWidget {
  const _ReceiveLine({required this.state, required this.strings});

  final FiatOnrampState state;
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offer = state.selectedOffer;
    final text = offer != null
        ? strings.youGetAbout(
            '${formatCryptoAmount(offer.quote.cryptoAmount)} '
            '${offer.quote.asset.id.symbol.configSymbol}',
          )
        : (state.isPricing ? strings.gettingPrices : null);
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _AddressSection extends StatelessWidget {
  const _AddressSection({
    required this.state,
    required this.strings,
    required this.onSelected,
    required this.onRetry,
  });

  final FiatOnrampState state;
  final FiatOnrampStrings strings;
  final ValueChanged<PubkeyInfo> onSelected;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!state.signedIn) return const SizedBox.shrink();
    final addresses = state.addresses?.keys ?? const <PubkeyInfo>[];
    final content = switch (state.addressesStatus) {
      FiatOnrampLoadStatus.loading => const LinearProgressIndicator(),
      FiatOnrampLoadStatus.failure => FiatOnrampFailureView(
        message: strings.noAddress,
        onRetry: onRetry,
        strings: strings,
      ),
      // One address needs no choosing.
      FiatOnrampLoadStatus.ready when addresses.length > 1 => FiatOnrampCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.receiveAddress,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            AddressSelectInput(
              addresses: addresses,
              selectedAddress: state.address,
              onAddressSelected: (address) {
                if (address != null) onSelected(address);
              },
              assetName: state.asset?.id.name ?? '',
              hint: strings.chooseAddress,
              copyTooltip: strings.copyAddress,
            ),
          ],
        ),
      ),
      _ => null,
    };
    if (content == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(top: 12), child: content);
  }
}

class _OffersSection extends StatelessWidget {
  const _OffersSection({
    required this.state,
    required this.strings,
    required this.onSelected,
    required this.onRetry,
    this.logoBuilder,
  });

  final FiatOnrampState state;
  final FiatOnrampStrings strings;
  final ValueChanged<FiatOffer> onSelected;
  final VoidCallback onRetry;
  final FiatProviderLogoBuilder? logoBuilder;

  @override
  Widget build(BuildContext context) {
    final offers = state.offers;
    if (state.offersStatus == FiatOnrampLoadStatus.failure) {
      return FiatOnrampFailureView(
        message: fiatFailureMessage(state.failure, strings),
        onRetry: onRetry,
        strings: strings,
      );
    }
    if (offers.isEmpty) {
      if (!state.isPricing) return const SizedBox.shrink();
      return FiatOnrampCard(
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Text(strings.gettingPrices),
          ],
        ),
      );
    }
    final selected = state.selectedOffer ?? offers.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FiatOfferCard(
          offer: selected,
          methodNames: [selected.method.name],
          logo: logoBuilder?.call(context, selected.method.providerId),
          isUpdating: state.isPricing,
          strings: strings,
        ),
        if (offers.length > 1) ...[
          const SizedBox(height: 12),
          FiatOfferChoices(
            offers: offers,
            selected: selected,
            onSelected: onSelected,
            strings: strings,
          ),
        ],
      ],
    );
  }
}
