import 'package:komodo_ui/src/defi/fiat_onramp/_fiat_checkout_launcher_io.dart'
    if (dart.library.js_interop) 'package:komodo_ui/src/defi/fiat_onramp/_fiat_checkout_launcher_web.dart';

/// Opens a provider's checkout page the way on-ramp providers require.
///
/// - **Web:** a new browser tab with the app's page as its referrer, which
///   providers check. [prepare] opens the tab while the buyer's tap still
///   counts, so the browser doesn't block it as a pop-up, and [open] loads
///   the page into it.
/// - **iOS and Android:** the platform's in-app browser, Safari View
///   Controller or Custom Tabs.
/// - **Desktop:** the default browser.
///
/// It never uses an embedded web view: providers' identity checks fail
/// there.
abstract interface class FiatCheckoutLauncher {
  /// The launcher for the platform the app runs on.
  factory FiatCheckoutLauncher() = PlatformFiatCheckoutLauncher;

  /// Gets ready to show a checkout page. Call it in the tap handler that
  /// starts checkout, before any `await`. [placeholder] is shown in the web
  /// tab until the page loads.
  void prepare({String? placeholder});

  /// Shows the checkout page at [url], which must be https. Returns whether
  /// it was shown.
  Future<bool> open(Uri url);

  /// Undoes [prepare] when checkout couldn't start.
  void cancel();
}
