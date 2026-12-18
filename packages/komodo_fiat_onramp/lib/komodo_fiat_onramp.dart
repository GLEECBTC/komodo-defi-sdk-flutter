/// Buying crypto with fiat through on-ramp providers that sit behind a
/// server-side proxy.
///
/// `FiatOnrampBloc` runs the purchase with no UI, over a
/// `FiatOnrampRepository` of providers such as `TransakFiatProvider`. The
/// host supplies its wallet through `FiatOnrampWallet` and remembers the
/// buyer's currency through `FiatPreferenceStore`.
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
export 'src/models/fiat_payment_method.dart';
export 'src/provider/fiat_onramp_provider.dart';
export 'src/provider/fiat_onramp_proxy_client.dart'
    show FiatOnrampProxyClient, FiatOnrampProxyConfig, FiatRefusalReader;
export 'src/transak/transak_fiat_provider.dart';
export 'src/transak/transak_order_channel.dart';
