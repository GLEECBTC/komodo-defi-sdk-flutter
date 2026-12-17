## 0.3.0

- Use provider-aware price history bounds, shared fetches, cache reuse and fallback.

## Unreleased

 - **FIX**(binance): price current values and 24h changes only from pairs
   that trade now. A halted pair still allows spot trading, so Binance claimed
   coins whose pairs had all stopped, such as KMD, failed every price lookup
   for lack of a candle and reported the 24h change frozen at the halt.
   History still uses a halted pair's older candles, and a coin whose USDT
   pair is halted is priced from another stablecoin pair that trades.
 - **FIX**(fallback): a rejected request (`ArgumentError`, `UnsupportedError`)
   no longer counts toward a repository's backoff. The Komodo feed now
   rejects a ticker its response leaves out, so a coin dropping out of the
   feed no longer benches it for every other coin.
 - **FEAT**(fallback): log at INFO when no repository supports an asset, at
   most once an hour for each asset, quote and request type
   (`unsupportedReportInterval`).
 - **FIX**(coinpaprika): start history requests at the first UTC midnight the
   plan accepts. CoinPaprika reads a date-only start as 00:00 UTC, so the
   first 90-day batch of a year was always refused.
 - **FIX**(coinpaprika): a 402 "not allowed in this plan" is a plan
   limitation and any other 402 a rate limit. Errors are thrown as
   `MarketDataApiException`, which `RepositoryFallbackMixin` backs off from
   when rate limited. Failed history batches rethrow so transient gaps cannot
   be mistaken for unavailable dates; a rate limit stops the remaining batches.
 - **FIX**(fallback): try each healthy provider after health changes reorder
   the list, and allow incomplete history results to continue to fallback.
 - **FEAT**(coingecko): fetch current prices and 24h changes with one
   `/simple/price` request for every coin looked up at about the same time,
   instead of a `/history` and a `/coins/markets` request per coin. Answers are
   reused for five minutes, a request also renews the coins looked up in the
   last ten minutes, and a failed request is not repeated for five minutes.
   `fetchCoinPrices` reads each coin on its own and sends at most 100 ids per
   request.
 - **FIX**(coingecko): refuse a current price CoinGecko last updated more than
   an hour ago. CoinGecko keeps serving the last price of a coin it no longer
   tracks, such as MCL's from May 2026.
 - **FIX**(coingecko): ask `/history` for the UTC day of a date. A device ahead
   of UTC asked for a day that had not begun in UTC, which CoinGecko refuses.

## 0.2.0 (2026-10-28)

 - **BREAKING** **PERF**(coinpaprika): use one bulk tickers response cached
   for five minutes for spot prices and 24h changes. Custom
   `ICoinPaprikaProvider` implementations must add `fetchTickers`. Coins
   absent from the provider's bulk response are unsupported and use fallback
   repositories; failed bulk requests also cool down for five minutes (#393).
 - **FIX**(market-data): parse CoinGecko 24h fields and live CoinPaprika
   markets. `CoinPaprikaMarket.marketUrl` is nullable; decimal quote values
   accept API numbers (#392).
 - **FIX**(storage): require `hive_ce` ^2.14.0 for recoverable box-open failures.
 - **TEST**(prices): replace live, expiring feed expectations with fixed HTTP
   responses so the package suite is deterministic (#407).
 - **CHORE**(deps): align SDK 0.9.0 workspace dependency constraints.

## 0.1.0+2 (unreleased)

 - **FIX**(coinpaprika): return current prices and 24h changes for stablecoin
   quotes such as the default USDT. CoinPaprika rejects stablecoin quotes, so
   the provider requests the underlying fiat and the response is keyed `USD`.
   The repository looked the quote up as `USDT`, so every lookup threw and fell
   through to the next repository. Both sides now use the new
   `coinPaprikaQuoteCurrency` getter on `QuoteCurrency`.

 - **FIX**(coinpaprika): parse ticker quote fields with a number in their
   name, such as `percent_change_24h` and `volume_24h`. They were read as
   `percent_change24h` and `volume24h`, so they always came back as 0.

 - **CHORE**(deps): require `komodo_defi_types` `^0.6.0` for SDK 0.8.0;
   retain this package version from the earlier preparation milestone.

 - **FIX**(deps): declare `collection`, which `id_resolution_strategy.dart`
   imports. It resolved only through the workspace, so `dart pub publish`
   rejected the package.

 - **FIX**(komodo-prices): request feed tickers updated within the last 1800
   seconds instead of 600. KMD's entry is sometimes over ten minutes old before
   the feed replaces it, so the old window dropped it for minutes at a time and
   its price lookups fell through to the fallback repositories.

## 0.1.0+1

 - **FIX**(coingecko): add a failure cooldown to avoid repeated failing requests (#346).
 - **FIX**(tron): restore TRX market-data ID resolution and repository fallback behaviour (#340).
 - **FIX**(models): accept numeric API values encoded as either `int` or `num` (#336).

## 0.1.0

> Note: This release has breaking changes.

 - **PERF**(logs): reduce market metrics log verbosity and duplication (#223).
 - **FIX**(sdk): close balance and pubkeysubscriptions on auth state changes (#232).
 - **FIX**(binance): use the per-coin supported quote currency list instead of the global cache (#224).
 - **FEAT**(cex-market-data): add CoinPaprika API provider as a fallback option (#215).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

## 0.0.3+1

 - Update a dependency to the latest release.

## 0.0.3

 - **FIX**(cex-market-data): coingecko ohlc parsing (#203).
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

## 0.0.2+1

 - **FEAT**(market-data): add support for multiple market data providers (#145).
 - **FEAT**: offline private key export (#160).
 - **FEAT**: migrate komodo_cex_market_data from komod-wallet (#37).

## 0.0.1

- Initial version.

## 0.0.2

- docs: README with bootstrap, config, and SDK integration examples
