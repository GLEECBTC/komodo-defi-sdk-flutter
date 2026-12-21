## 0.1.0

 - **FEAT**: buy crypto with fiat through on-ramp providers behind a
   server-side proxy: `FiatOnrampRepository` over any number of providers,
   with ranked offers and checkout, and a headless `FiatOnrampBloc` for the
   whole purchase.
 - **FEAT**: `FiatOrderBook` follows every order opened through the
   repository until it ends, whatever page is open. It keeps each wallet's
   orders in a host `FiatOrderStore`, follows them again after a restart,
   reopens a dropped feed with a growing wait, and says in
   `FiatOrder.tracking` whether a status is live, may have missed a change
   while the feed was down, or is no longer followed. A store that fails to
   read is never written over.
 - **FEAT**: Transak as the first provider. Checkout opens Transak's own
   page through a single-use session, and orders are followed on Transak's
   public order channel. `contract/transak_proxy.json` describes the proxy
   route.
 - **FEAT**: `FiatAssetListing` matches a provider's coins to wallet assets
   by EVM chain id, contract or mint address and CoinGecko id, with no table
   per provider, and never guesses a chain.
