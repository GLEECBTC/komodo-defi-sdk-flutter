import 'package:flutter/material.dart';
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_onramp_card.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_onramp_strings.dart';

/// How [order] is going, with a way to buy again.
class FiatOrderPanel extends StatelessWidget {
  /// Creates the panel for [order].
  const FiatOrderPanel({
    required this.order,
    required this.onBuyAgain,
    this.onOpenCheckout,
    this.strings = const FiatOnrampStrings(),
    super.key,
  });

  /// The order, as the app follows it.
  final FiatOrder order;

  /// Called to start a new purchase.
  final VoidCallback onBuyAgain;

  /// Called to show the checkout page again. The panel offers it until the
  /// provider has the payment: the browser may have blocked the page, or the
  /// buyer closed it.
  final VoidCallback? onOpenCheckout;

  /// The texts shown.
  final FiatOnrampStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = order.status;
    final (icon, color, message) = switch (status) {
      null when order.tracking == FiatOrderTracking.stopped => (
        Icons.help_outline,
        colors.primary,
        strings.orderUnconfirmed(order.providerName),
      ),
      null => (
        Icons.open_in_new,
        colors.primary,
        strings.orderOpened(order.providerName),
      ),
      FiatOrderStatus.pendingPayment => (
        Icons.hourglass_top,
        colors.primary,
        strings.orderPendingPayment,
      ),
      FiatOrderStatus.inProgress => (
        Icons.sync,
        colors.primary,
        strings.orderInProgress,
      ),
      FiatOrderStatus.success => (
        Icons.check_circle,
        colors.primary,
        strings.orderSucceeded,
      ),
      FiatOrderStatus.failed => (
        Icons.error,
        colors.error,
        strings.orderFailed,
      ),
    };
    final provider = order.providerName;
    final note = switch (order.tracking) {
      _ when !order.isOpen => null,
      FiatOrderTracking.interrupted => strings.orderReconnecting(provider),
      FiatOrderTracking.resumed => strings.orderMayBeOutOfDate(provider),
      FiatOrderTracking.stopped => strings.orderNotTracked(provider),
      FiatOrderTracking.connecting || FiatOrderTracking.live => null,
    };
    return FiatOnrampCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: color),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (note != null) ...[
            const SizedBox(height: 8),
            Text(
              note,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if (order.isOpen && order.tracking != FiatOrderTracking.stopped) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 24),
          if (onOpenCheckout != null &&
              (status == null || status == FiatOrderStatus.pendingPayment)) ...[
            FilledButton(
              onPressed: onOpenCheckout,
              child: Text(strings.openCheckout),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton(onPressed: onBuyAgain, child: Text(strings.buyAgain)),
        ],
      ),
    );
  }
}
