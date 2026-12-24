import 'dart:async';

import 'package:flutter/material.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_form.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_checkout_launcher.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_failure_view.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_format.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_pickers.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_order_panel.dart';

export 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_form.dart'
    show FiatProviderLogoBuilder, FiatSubmitWrapper;

/// The whole purchase, run by [bloc]: the amount, what to buy, the receive
/// address, the providers' offers and checkout, then the order's progress.
///
/// Create the bloc once, start it, and close it when the screen goes away:
///
/// ```dart
/// late final _onramp = FiatOnrampBloc(
///   repository: repository,
///   wallet: wallet,
///   preferences: preferences,
///   initialAmount: '100',
/// )..add(const FiatOnrampStarted(signedIn: true));
///
/// @override
/// Widget build(BuildContext context) => FiatOnrampView(bloc: _onramp);
///
/// @override
/// void dispose() {
///   _onramp.close();
///   super.dispose();
/// }
/// ```
///
/// The view opens each checkout itself, the way providers require (see
/// [FiatCheckoutLauncher]), and scrolls its own content. The host tells
/// [bloc] when the wallet signs in or out, and closes it.
class FiatOnrampView extends StatefulWidget {
  /// Creates the view of [bloc].
  const FiatOnrampView({
    required this.bloc,
    this.strings = const FiatOnrampStrings(),
    this.launcher,
    this.providerLogoBuilder,
    this.fiatIconBuilder,
    this.submitWrapper,
    this.scrollController,
    this.padding = const EdgeInsets.all(16),
    this.maxWidth = 480,
    super.key,
  });

  /// The purchase.
  final FiatOnrampBloc bloc;

  /// The texts shown.
  final FiatOnrampStrings strings;

  /// Opens checkout pages. Defaults to the platform's launcher.
  final FiatCheckoutLauncher? launcher;

  /// Builds a provider's logo. Defaults to its initial.
  final FiatProviderLogoBuilder? providerLogoBuilder;

  /// Builds a fiat currency's icon in the currency picker.
  final FiatIconBuilder? fiatIconBuilder;

  /// Wraps the continue button, for example to ask the buyer to sign in.
  final FiatSubmitWrapper? submitWrapper;

  /// Controls the view's scrolling, for example to attach a scrollbar.
  final ScrollController? scrollController;

  /// The space around the content.
  final EdgeInsetsGeometry padding;

  /// The widest the content gets.
  final double maxWidth;

  @override
  State<FiatOnrampView> createState() => _FiatOnrampViewState();
}

class _FiatOnrampViewState extends State<FiatOnrampView> {
  late FiatCheckoutLauncher _launcher;
  late FiatOnrampState _state;
  StreamSubscription<FiatOnrampState>? _subscription;

  FiatOnrampBloc get _bloc => widget.bloc;

  @override
  void initState() {
    super.initState();
    _launcher = widget.launcher ?? FiatCheckoutLauncher();
    _subscribe();
  }

  @override
  void didUpdateWidget(FiatOnrampView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.launcher != oldWidget.launcher) {
      _launcher = widget.launcher ?? FiatCheckoutLauncher();
    }
    if (widget.bloc != oldWidget.bloc) _subscribe();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _launcher.cancel();
    super.dispose();
  }

  void _subscribe() {
    unawaited(_subscription?.cancel());
    _state = _bloc.state;
    _subscription = _bloc.stream.listen(_onState);
  }

  void _onState(FiatOnrampState next) {
    final previous = _state;
    final checkout = next.checkout;
    if (checkout != null && checkout != previous.checkout) {
      unawaited(_launcher.open(checkout.url));
    } else if (previous.submitting && !next.submitting) {
      _launcher.cancel();
    }
    setState(() => _state = next);
  }

  void _submit() {
    if (!_bloc.state.canSubmit) return;
    // Before any await: the web tab must open within the buyer's tap.
    _launcher.prepare(placeholder: widget.strings.openingCheckout);
    _bloc.add(const FiatOnrampSubmitted());
  }

  Future<void> _pickAsset() async {
    final asset = await showFiatAssetPicker(
      context: context,
      assets: _state.assets,
      selected: _state.asset?.id,
      strings: widget.strings,
    );
    if (asset != null) _bloc.add(FiatOnrampAssetSelected(asset.id));
  }

  Future<void> _pickCurrency() async {
    final fiat = await showFiatCurrencyPicker(
      context: context,
      currencies: _state.fiats,
      selected: _state.fiat,
      iconBuilder: widget.fiatIconBuilder,
      strings: widget.strings,
    );
    if (fiat != null) _bloc.add(FiatOnrampFiatSelected(fiat));
  }

  void _retry() => _bloc.add(const FiatOnrampRetried());

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: widget.scrollController,
    padding: widget.padding,
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        child: _content(_state),
      ),
    ),
  );

  Widget _content(FiatOnrampState state) {
    final strings = widget.strings;
    switch (state.catalogueStatus) {
      case FiatOnrampLoadStatus.initial || FiatOnrampLoadStatus.loading:
        return const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        );
      case FiatOnrampLoadStatus.failure:
        return FiatOnrampFailureView(
          message: fiatFailureMessage(state.failure, strings),
          onRetry: _retry,
          strings: strings,
        );
      case FiatOnrampLoadStatus.ready:
        if (state.order case final order?) {
          final checkout = state.checkout;
          return FiatOrderPanel(
            order: order,
            onBuyAgain: () => _bloc.add(const FiatOnrampOrderDismissed()),
            // A tap lets the browser open the page it may have blocked. Only
            // an order opened on this visit still has its page.
            onOpenCheckout: checkout?.orderId == order.id
                ? () => unawaited(_launcher.open(checkout!.url))
                : null,
            strings: strings,
          );
        }
        return FiatOnrampForm(
          state: state,
          strings: strings,
          onAmountChanged: (text) => _bloc.add(FiatOnrampAmountChanged(text)),
          onCurrencyPressed: state.fiats.length > 1 ? _pickCurrency : null,
          onAssetPressed: state.assets.length > 1 ? _pickAsset : null,
          onAddressSelected: (address) =>
              _bloc.add(FiatOnrampAddressSelected(address)),
          onOfferSelected: (offer) => _bloc.add(FiatOnrampOfferSelected(offer)),
          onRetry: _retry,
          onSubmit: _submit,
          providerLogoBuilder: widget.providerLogoBuilder,
          submitWrapper: widget.submitWrapper,
        );
    }
  }
}
