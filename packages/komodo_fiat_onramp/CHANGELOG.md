## 0.1.0

 - **FEAT**: buy crypto with fiat through on-ramp providers behind a
   server-side proxy: `FiatOnrampRepository` over any number of providers,
   with ranked offers, checkout and order tracking, and a headless
   `FiatOnrampBloc` for the whole purchase.
 - **FEAT**: Transak as the first provider. Checkout opens Transak's own
   page through a single-use session, and orders are followed on Transak's
   public order channel. `contract/transak_proxy.json` describes the proxy
   route.
 - **FEAT**: `FiatAssetListing` matches a provider's coins to wallet assets
   by EVM chain id, contract or mint address and CoinGecko id, with no table
   per provider, and never guesses a chain.
