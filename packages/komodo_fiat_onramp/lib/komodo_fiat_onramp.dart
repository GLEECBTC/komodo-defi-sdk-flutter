/// Buying crypto with fiat through on-ramp providers that sit behind a
/// server-side proxy.
///
/// `FiatOnrampBloc` runs the purchase with no UI, over a
/// `FiatOnrampRepository` of providers such as `TransakFiatProvider`. The
/// repository lives as long as the host: its `FiatOrderBook` follows each
/// order until it ends. The host supplies its wallet through
/// `FiatOnrampWallet`, remembers the buyer's currency through
/// `FiatPreferenceStore` and keeps orders between runs through
/// `FiatOrderStore`.
library;

export 'src/bloc/fiat_onramp_bloc.dart';
export 'src/fiat_onramp_repository.dart';
export 'src/host/fiat_onramp_host.dart';
export 'src/models/fiat_amount.dart';
export 'src/models/fiat_asset_listing.dart';
export 'src/models/fiat_checkout.dart';
export 'src/models/fiat_currency.dart';
export 'src/models/fiat_offer.dart';
export 'src/models/fiat_onramp_failure.dart';
export 'src/models/fiat_order.dart';
export 'src/models/fiat_payment_method.dart';
export 'src/orders/fiat_order_book.dart';
export 'src/orders/fiat_order_follower.dart' show FiatRetryPolicy;
export 'src/provider/fiat_onramp_provider.dart';
export 'src/provider/fiat_onramp_proxy_client.dart'
    show FiatOnrampProxyClient, FiatOnrampProxyConfig, FiatRefusalReader;
export 'src/provider/fiat_order_feed.dart';
export 'src/transak/transak_fiat_provider.dart';
export 'src/transak/transak_order_channel.dart';
