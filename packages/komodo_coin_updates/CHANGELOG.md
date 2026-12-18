## 2.3.0

- Preserve Solana catalog metadata and support scoped catalog and custom-token storage.

## 2.2.0 (2026-10-28)

 - **CHORE**(deps): align SDK 0.9.0 workspace dependency constraints.

 - **FIX**(coins): fill missing native fee models for Base, Mantle, Monad and Avalanche on bundled, cached and refreshed configurations. Preserve explicit settings; tokens inherit the platform in KDF.

 - **CHORE**(deps): require `hive_ce` `^2.14.0`. Older releases report a box
   that fails to open as an uncaught async error even though the custom token
   storage catches the failure and retries.

## 2.1.1 (2026-09-24)

 - **SECURITY**(seed-nodes): keep the configured URL out of seed-node fetch
   failures by building the URI inside the same diagnostic boundary as transport
   and response parsing, and raising a dedicated failure type.

 - **CHORE**(deps): align workspace requirements with SDK 0.8.0:
   `komodo_defi_types` `^0.6.0`.

## 2.1.0 — preparation history

 - **FEAT**(config): add `CoinConfigTransformer.additionalTransforms`, applied
   after the built-in normalization set so an application can amend normalized
   asset configuration without replacing SDK defaults.
 - **FEAT**(tron): add `TronQuickNodeTransform`, keeping mainnet TRX and TRC20
   assets pointed at the Gleec proxy while preserving upstream fallback nodes.
 - **FIX**(custom-tokens): stop rejecting a re-store of an existing custom token
   as a contract collision. Assets read back through `AssetAdapter` are rebuilt
   without known parent ids, so the stored copy never carries a `parentId`;
   comparing that absence against a live parsed parent made every `upsert` and
   `addCustomTokenIfNotExists` on an existing token throw. Parents are now only
   compared when both sides carry one - a differing contract address still
   conflicts.

## 2.0.1 — preparation history

 - Update a dependency to the latest release.

## 2.0.0 — preparation history

> Note: This release has breaking changes.

 - **PERF**(logs): reduce market metrics log verbosity and duplication (#223).
 - **FIX**(startup): handle 6133 seed fallback and invalid configs (#318).
 - **FIX**(config): loosen types for needs transform check and fix lightwalletservers type.
 - **FIX**(config): add ssl-only transform for native platforms.
 - **FIX**(sdk): close balance and pubkeysubscriptions on auth state changes (#232).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FEAT**(sdk): add token safety and fee support helpers (#319).
 - **FEAT**(coins): Add TRON and TRC20 support (#316).
 - **FEAT**(message-signing): Add AddressPath type and refactor to use Asset/PubkeyInfo (#231).
 - **FEAT**(coin-config): add custom token support to coin config manager (#225).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

## 1.1.1

 - Update a dependency to the latest release.

## 1.1.0

 - **FIX**(deps): misc deps fixes.
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

## 1.0.1

> Note: This release has breaking changes.

 - **FIX**(deps): misc deps fixes.
 - **FIX**: unify+upgrade Dart/Flutter versions.
 - **FEAT**(seed): update seed node format (#87).
 - **FEAT**: add configurable seed node system with remote fetching (#85).
 - **FEAT**: runtime coin updates  (#38).
 - **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).

## 1.0.0

- chore: add LICENSE; loosen hive constraints; hosted komodo_defi_types
