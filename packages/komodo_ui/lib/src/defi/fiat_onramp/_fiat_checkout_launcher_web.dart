import 'package:komodo_ui/src/defi/fiat_onramp/fiat_checkout_launcher.dart';
import 'package:web/web.dart' as web;

/// Opens checkout in a new browser tab that keeps the app's page as its
/// referrer, which `url_launcher` drops.
class PlatformFiatCheckoutLauncher implements FiatCheckoutLauncher {
  web.Window? _tab;

  @override
  void prepare({String? placeholder}) {
    cancel();
    final tab = web.window.open('', '_blank');
    if (tab == null) return;
    if (placeholder != null) {
      tab.document.title = placeholder;
      tab.document.body?.textContent = placeholder;
    }
    _tab = tab;
  }

  @override
  Future<bool> open(Uri url) async {
    if (url.scheme != 'https') {
      cancel();
      return false;
    }
    final tab = _tab;
    _tab = null;
    if (tab != null && !tab.closed) {
      // The provider's page must not reach back into the app.
      tab.opener = null;
      tab.location.href = url.toString();
      return true;
    }
    // No tab was prepared, or the buyer closed it. Without a tap to open it
    // in, the browser may block the new tab as a pop-up, which the result
    // then says. A `noopener` tab would return no window either way.
    final opened = web.window.open(url.toString(), '_blank');
    if (opened == null) return false;
    opened.opener = null;
    return true;
  }

  @override
  void cancel() {
    _tab?.close();
    _tab = null;
  }
}
