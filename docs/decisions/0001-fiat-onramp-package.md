# 0001 The fiat on-ramp is its own package

- Status: accepted 2026-12-17 by the SDK maintainers
- Move: extend
- Context:
  - Buying crypto with fiat lived inside one host app. It was built on that app's coin types, named providers by string ids and matched provider coins to wallet assets with ticker heuristics. A second host app needs the same feature.
  - An on-ramp provider prices and sells through its own API, which takes a partner key that must stay on a server, and it finishes each purchase on its own checkout page, in a browser. None of this drives KDF.
  - The duties are the same in every host: list what the wallet can buy, price it with each provider, open a checkout through a proxy that holds the key, and follow the order to its end.
- Options:
  1. **Keep the feature in each host app.** This changes nothing in the SDK, but each host writes the matching, pricing and order following again, and learns each provider's quirks again.
  2. **A manager in `komodo_defi_sdk`.** Its managers own the duties that drive KDF, which the on-ramp doesn't. It would widen an already wide interface and bring HTTP and WebSocket clients into the core package.
  3. **A pure-Dart package for the domain, with widgets in `komodo_ui`.** The new package holds the models, the provider interface, the proxy client, the repository and a bloc with no UI. `komodo_ui` gets presentational widgets and a view bound to that bloc.
- Decision: option 3.
  - `packages/komodo_fiat_onramp` depends on `komodo_defi_types` and on no other SDK package, which puts it at layer 2.
  - `komodo_ui` (layer 5) holds the widgets under `lib/src/defi/fiat_onramp/` and depends on the new package. That dependency points down.
  - The proxy route's contract, `packages/komodo_fiat_onramp/contract/transak_proxy.json`, is the single source of truth for any proxy that serves the route.
- Consequences:
  - **Easier.**
    - A host adds Buy with a repository, two small adapters (its wallet's assets and addresses, and a store for the chosen currency) and `FiatOnrampView`.
    - A new provider implements `FiatOnrampProvider`.
    - Provider listings are matched to wallet assets by standard identifiers: the EVM chain id, the token's contract or mint address, and the CoinGecko id. No per-provider network table is needed.
  - **Harder.**
    - A provider's partner key has to sit behind a proxy that implements the contract, and each host configures the proxy's URL and its referrer domain.
    - `komodo_ui` gains `komodo_fiat_onramp`, `url_launcher` and `web` as dependencies. Because `komodo_ui` is published, `komodo_fiat_onramp` is published with it, in the same release.
  - **Known gaps.** An asset whose coins config has no CoinGecko id can't be matched to a native-coin listing, so it isn't offered until the config gains one. An EVM listing that gives no chain id is not offered either, because its chain can't be told. Nor is a native-coin listing whose CoinGecko id belongs to assets on different chains, such as a coin and its twin on another chain.
- Confirmation:
  - The package's `pubspec.yaml` declares no SDK package but `komodo_defi_types`, and `komodo_ui` reaches it only through its public library. Review keeps both true: the workspace has no automated layer check yet.
  - `test/contract_test.dart` checks every request the Transak provider sends against the contract.
  - The matching rules are tested against real coins configs and a real provider catalogue (`test/models/fiat_asset_listing_test.dart`).
  - The package's tests and `komodo_ui`'s widget tests run in CI.
