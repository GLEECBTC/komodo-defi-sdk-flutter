# Komodo Fiat On-ramp

Buy crypto with fiat through on-ramp providers, delivered straight to the wallet's own addresses.

- One repository over any number of providers: currencies, purchasable assets, ranked offers and checkout.
- An order book that follows every order until it ends, whatever page is open, keeps each wallet's orders and follows them again after a restart.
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
// Open checkout.url in the platform browser. The repository follows the
// order from here on:
onramp.orders.watch().listen((orders) => print(orders.first));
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

When `state.checkout` changes to a page, the host opens it once in the platform browser. The repository follows the order from then on, whether or not the bloc is open. `state.order` is the latest order the buyer has not dismissed: its status, and how it is followed.

`state.canSubmit` is true only when the selected offer is a real quote for exactly the currency, asset and amount on screen.

## Orders

`onramp.orders` is a `FiatOrderBook`. It records every order `createCheckout` opens and follows it through its provider until it ends. Create one repository when the app starts and `dispose` it when the app shuts down, so that an order is followed while the buyer is elsewhere in the app.

```dart
final onramp = FiatOnrampRepository(
  providers: [transak],
  orderStore: myOrderStore, // keeps orders across restarts
  walletKeys: signedInWalletKeys, // Stream<String?>: one list per wallet
);

onramp.orders.watch().listen((orders) {
  for (final order in orders) {
    print('${order.status} ${order.tracking}');
  }
});
```

- A `FiatOrderStore` keeps each wallet's orders as JSON; without one they live in memory. With `walletKeys`, the book reads the signed-in wallet's orders, follows them again, and stops following them when another wallet signs in or the stream fails or ends.
  - A wallet's key must stay the same across runs: its orders are kept under it.
  - The book writes to a wallet's store only after reading it, and reads only after earlier writes finish. If a read fails, the book writes nothing for that wallet until it signs in again, so the stored orders survive.
  - The book logs what a store throws, so keep orders out of error messages: an order's tracking reference lets anyone follow it. An ended order is stored without one.
- `order.tracking` says how far to trust `order.status`:
  - `connecting`: the feed of a new order is opening;
  - `live`: the feed is open, and every status since the last one has arrived;
  - `interrupted`: the feed dropped, or nothing followed the order while the app was closed, and it is being reopened, with a longer wait after each failure, for as long as the order is followed;
  - `resumed`: the feed is open again, but a status sent while it was down may be lost, until the provider reports the next one;
  - `stopped`: the order ended, the provider refused its feed, or it went too long without news.
- An order is followed for three days after its last news, and kept for seven. An order the provider never reports on is followed for an hour. If its feed was heard all that hour, the buyer left the checkout and the order is dropped. Otherwise it stays, as `stopped`, since the buyer may have paid while the feed was down.
- `dismiss(id)` hides an order. An open one is still followed until it ends or following it stops. `forget(id)` drops an order at once, for a checkout that never reached the buyer.

Transak's order channel does not replay what it published while a connection was down. A status sent then never arrives, so the order shows the last status that did, as `resumed`, until the next one comes.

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
