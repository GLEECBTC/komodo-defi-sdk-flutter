import 'package:flutter/foundation.dart';
import 'package:komodo_ui/src/defi/fiat_onramp/fiat_checkout_launcher.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens checkout in the in-app browser on iOS and Android, and in the
/// default browser elsewhere.
class PlatformFiatCheckoutLauncher implements FiatCheckoutLauncher {
  @override
  void prepare({String? placeholder}) {}

  @override
  Future<bool> open(Uri url) async {
    if (url.scheme != 'https') return false;
    final inApp =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android;
    if (inApp && await _launch(url, LaunchMode.inAppBrowserView)) return true;
    return _launch(url, LaunchMode.externalApplication);
  }

  @override
  void cancel() {}

  static Future<bool> _launch(Uri url, LaunchMode mode) async {
    try {
      return await launchUrl(url, mode: mode);
    } on Exception {
      return false;
    }
  }
}
