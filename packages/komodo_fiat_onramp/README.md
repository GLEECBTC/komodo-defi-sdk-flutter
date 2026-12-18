# Komodo Fiat On-ramp

Buy crypto with fiat through on-ramp providers, delivered straight to the wallet's own addresses.

- One repository over any number of providers: currencies, purchasable assets, ranked offers, checkout and order tracking.
- A headless `FiatOnrampBloc` that runs the whole purchase, for any Flutter UI. `komodo_ui` has widgets for it.
- [Transak](https://transak.com) as the first provider.

The package is pure Dart. It never holds a provider's API key or secret: every provider call goes through a server-side proxy that the host runs.

## Quick start

```dart
import 'package:komodo_fiat_onramp/komodo_fiat_onramp.dart';

final onramp = FiatOnrampRepository(
  providers: [
    TransakFiatProvider(
      proxy: FiatOnrampProxyConfig(
        baseUrl: Uri.parse('https://onramp-proxy.example.com'),
        testMode: true, // Transak's sandbox
      ),
      // The domain or app id Transak knows the app by.
      referrerDomain: 'wallet.example.com',
    ),
  ],
);

final sold = await onramp.purchasableAssets(walletAssets);
final fiats = await onramp.fiatCurrencies();
final offers = await onramp.offers(
  fiat: fiats.first,
  asset: sold.first,
  amount: Decimal.fromInt(100),
);
final checkout = await onramp.createCheckout(
  offer: offers.first, // best first
  address: receiveAddress,
);
// Open checkout.url in the platform browser, then follow the order:
onramp.watchOrder(checkout).listen(print);
```

Every failure is a `FiatOnrampFailure`:

- `FiatProviderRejected` means the provider refused the request for a reason the buyer should read, such as an amount over a limit.
- `FiatProviderUnavailable` means no usable answer came back. `credentialsRejected` says the proxy's keys were refused.

The repository leaves out a provider that fails as long as another one answers. It turns anything else a provider throws into `FiatProviderUnavailable`.

## With the bloc

`FiatOnrampBloc` runs the purchase with no UI. The host gives it two things:

- a `FiatOnrampWallet`: its assets and the receive addresses for one of them;
- a `FiatPreferenceStore`: the buyer's last currency.

```dart
final bloc = FiatOnrampBloc(
  repository: onramp,
  wallet: myWallet,
  preferences: myPreferences,
  initialAmount: '100',
)..add(const FiatOnrampStarted(signedIn: true));
```

When `state.checkout` changes to a page, the host opens it once in the platform browser. The bloc then follows the order into `state.orderStatus`.

`state.canSubmit` is true only when the selected offer is a real quote for exactly the currency, asset and amount on screen.

## How assets are matched

Providers name chains and coins their own way. A provider describes each coin it sells as a `FiatAssetListing`, using standard identifiers, and `listing.matches(asset)` compares those with the asset's config:

| The listing names | It matches |
|---|---|
| an EVM chain id and a contract address | the token with that address on that chain |
| an EVM chain id only | that chain's native coin |
| a contract or mint address, with no EVM chain id | the non-EVM token with that address |
| a CoinGecko id only | the non-EVM native coin with that CoinGecko id |

It never guesses a chain.

- An EVM asset matches only a listing that names its chain id, because one coin, and often one contract address, exists on many EVM chains.
- A testnet asset matches nothing.
- `listings.listingFor(asset)` returns null when two different listings match.
- `listings.listingsFor(assets)` also drops a listing that assets of different kinds match, such as a coin's own chain and a twin on another chain with the same CoinGecko id. That is why a provider's `purchasableAssets` takes every asset the wallet knows.

New chains and tokens therefore need no code here. An asset that is not matched usually lacks an identifier: either the provider gives no chain id for an EVM network, or the asset's config has no `coingecko_id`.

## The proxy

The proxy keeps the provider's credentials, forwards only the calls a client may make, and validates every parameter.

`contract/transak_proxy.json` is the single source of truth for the Transak route. It covers:
- every endpoint;
- the rule for each parameter and field;
- what the proxy injects;
- the access-token and user-IP rules;
- the limits it enforces, its error shapes and statuses, and CORS;
- the client rules.

Values that belong to one deployment are in a deployment file the proxy loads with the contract: the environment variables that hold its keys, its referrer domains, its CORS origins and, for a proxy behind a reverse proxy, the header that carries the user's IP. `test/contract_test.dart` checks every request `TransakFiatProvider` sends against the contract.

Each request is `GET` or `POST` to `<baseUrl>/api/v1/transak?endpoint=<path>&is_test_mode=<true|false>&…`.

## Adding a provider

Implement `FiatOnrampProvider` and reach the provider through a `FiatOnrampProxyClient`. Describe its catalogue as `FiatAssetListing`s, so that `listingsFor` matches it to the wallet's assets in `purchasableAssets` and `listingFor` finds an asset's listing when pricing. Then add the provider to the repository's list.

## Development

```sh
flutter test   # from this package
dart analyze
```
