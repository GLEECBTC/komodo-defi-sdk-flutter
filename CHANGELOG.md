# Change Log

All notable changes to this project will be documented in this file.
See [Conventional Commits](https://conventionalcommits.org) for commit guidelines.

## SDK 0.10.0 release candidate

See the [migration guide and package versions](docs/RELEASE_0.10.0.md) and
[release checklist](docs/RELEASE_0.10.0_CHECKLIST.md).

### Additions

- **Solana and SPL wallet support** — Add catalog-driven activation, SOL and
  classic SPL balance and transaction history handling, and reviewed send
  intents with durable tracking for uncertain submissions. Trading and
  withdrawal capabilities follow the engine and catalog policy.
  [SDK#448](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/448) ·
  [SDK#454](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/454)
- **Wallet provisioning and fresh authorization** — Resume interrupted
  creation by provisioning identity and verify credentials against the expected
  wallet and session before sensitive actions. A committed deletion can retry
  local catalog cleanup without repeating the engine deletion.
  [SDK#448](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/448) ·
  [SDK#450](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/450)
- **Device vault plugin** — The new `komodo_device_vault` package keeps
  secrets behind the device owner's check on iOS, macOS and Android. Its
  storage names and security settings come from the app's native
  configuration, listed in the migration guide. No SDK package depends on it.
  [SDK#485](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/485)
- **Wallet-owned KDF executable on Windows** — Builds with
  `--dart-define=GLEEC_WINDOWS_EXECUTABLE_KDF=true` run `kdf.exe` from the
  app's directory instead of loading the KDF library. The startup
  configuration, credentials included, reaches the process only through a
  per-launch named pipe that only the current user can open, and a job object
  ends the process with the app.
  [SDK#472](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/472)
- **Swift Package Manager for Apple builds** — Apps can build for iOS and
  macOS with Swift Package Manager. `dart run
  komodo_defi_framework:prepare_apple_kdf ios` (or `macos`) verifies the
  pinned KDF archive and packages it as a local XCFramework. On iOS, KDF links
  into its own dynamic framework, so archived apps keep its exports.
  [SDK#468](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/468) ·
  [SDK#482](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/482)
- **Engine starts without waiting for seed nodes** —
  `KomodoDefiSdkConfig.refreshSeedNodesInBackground`, off by default, lets an
  engine the SDK starts use the last fetched or bundled seed-node list instead
  of waiting up to 15 seconds for the remote list, which then refreshes in the
  background.
  [SDK#489](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/489)

### Migration

- Custom `IAuthService` implementations and test doubles must provide
  `verifyPassword` and `retryWalletDeletionCleanup` and accept the additional
  named parameters on `register`, `updatePassword` and `deleteWallet`. Callers
  of the default `KdfAuthService` can pass the expected wallet and session into
  sensitive operations. The defaults preserve the existing simple call forms.
  [SDK#445](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/445) ·
  [SDK#448](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/448)
- `CoinGeckoRepository` now takes current prices and 24-hour changes from
  `fetchCoinPrices`. Custom `ICoinGeckoProvider` implementations must return
  each coin's `lastUpdatedTimestamp` and `change24h` there.
  [SDK#491](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/491)

### Fixes

- **Start KDF with the SDK asset catalog** — On startup KDF receives the same
  resolved catalog the SDK uses for activation. This keeps SPL metadata and
  other catalog updates consistent across initial launch and session restart.
  [SDK#455](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/455)
- **Native Electrum servers are no longer paced** ([@CharlVS]) — ElectrumX
  1.18+ pads replies on its TCP/SSL ports and, once a session has received
  about 1 KB, holds small replies until a second has passed since its last
  send. Native KDF waits for each reply, so activation, balances and UTXO
  history ran at one request per second, while the web build, on WSS, did
  not. Native builds now reach WSS servers through a loopback bridge in the
  framework (`ElectrumBridgingKdfOperations`), keeping SSL as fallback. The
  first KMD balance went from 13.3 s to 1.2–1.5 s, and a 43-address BTC
  wallet's from 91 s to 3.7–4.2 s. Build with
  `--dart-define=KDF_ELECTRUM_WS_BRIDGE=false` to keep the SSL servers alone.
  [SDK#460](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/460)
- **iOS backups leave out the KDF data directory** ([@CharlVS]) —
  `KdfStartupConfig` marks `Documents/.kdf` as excluded from iCloud and
  Finder device backups at every start. The directory holds each wallet's
  password-encrypted seed. Standard iCloud Backup is encrypted with keys
  Apple holds, so anyone who took over the Apple Account could restore the
  file and guess the password offline. A new or restored iPhone now starts
  without the wallet, as Android already does, and the recovery phrase
  restores it. macOS keeps its backups: there the flag would opt out of Time
  Machine, whose disks the user holds.
  [SDK#456](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/456)
- **More open files for native KDF** ([@CharlVS]) — Before KDF starts, the
  framework raises the process's open-file soft limit to 10240, capped at the
  hard limit and never lowered. iOS and macOS apps start at 256, or 2560 once
  Foundation initializes `NSFileHandle`, and KDF shares that budget with the
  app. 10240 is the kernel's per-process ceiling on devices with less than
  12 GB of RAM.
  [SDK#459](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/459)
- **KDF data leaves Documents on Windows and Linux** ([@CharlVS]) — With the
  new `KomodoDefiSdkConfig.desktopDataDirectory`, KDF keeps its data in
  `%LOCALAPPDATA%\<windowsFolder>\kdf` or `$XDG_DATA_HOME/<linuxFolder>/kdf`
  instead of `Documents/.kdf`. Windows often backs Documents up to OneDrive,
  which uploaded each wallet's password-encrypted seed and synced KDF's
  databases while they were written. Before KDF first starts, the old folder
  is renamed `.kdf.moved` and a README takes its place; its data is copied,
  every file is read back and compared, and one rename commits the copy.
  A running KDF defers migration and cleanup. After the first successful wallet
  open from the new folder and a seven-day grace period, cleanup removes only
  the unchanged files in `.kdf.moved`. A failure before the commit puts the
  old folder back, and the next start tries again. Without the setting,
  nothing changes.
  [SDK#458](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/458)
- **Market-data history retries** ([@CharlVS]) — CoinPaprika history requests
  start at the first UTC midnight the plan accepts. CoinPaprika reads a
  date-only start as 00:00 UTC, so the first 90-day batch of a year was always
  refused. A 402 "not allowed in this plan" is a plan limitation; any other 402
  is a rate limit, thrown as a typed `MarketDataApiException` that repository
  fallback backs off from. Failed history batches throw so fallback
  repositories are tried and temporary gaps are not cached as unavailable.
  `CexMarketDataManager` keeps past days' prices across its five-minute cache
  rotation, waits an hour before asking again for a past day no repository
  priced, and prices today with the current price. Repeated
  `fiatPriceHistory` calls no longer re-request a coin's whole history.
  Partial history is completed from other providers; rate-limit reordering
  does not skip healthy providers. Future dates remain unavailable, and a
  request spanning midnight cannot permanently cache an unfinished day.
  [SDK#448](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/448)
- **Activation backs off from assets that keep failing** ([@CharlVS]) —
  After three consecutive activation failures with the same error,
  `SharedActivationCoordinator` refuses further attempts for that asset
  without contacting KDF, with an `ActivationDeferredException`. It waits one
  minute, doubling up to 30 minutes. A success, a different error, a wallet
  change, a policy lookup that recovers from `unavailable`, changed
  restrictions or `KomodoDefiSdk.resetActivationBackoff` starts over.
  `activationDeferral` reports the deferral in force. Balance recovery for an
  asset that failed to activate now polls alone instead of also running a
  stale-balance guard on the same 30-second interval. Concurrent callers that
  both missed the pending-activation check now share one attempt.
  [SDK#461](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/461)
- **Resumed creation checks the recovery phrase** — When a `register` retry
  finds the wallet already saved in KDF, it checks the supplied recovery
  phrase and wallet type against that wallet before resuming, and throws
  `AuthException` on a mismatch.
  [SDK#467](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/467)
- **Faster engine starts** — A native-library start checks RPC readiness at
  once, then every 50 ms for the first second and every 250 ms after that,
  instead of sleeping 500 ms before each check. A sign-in that replaces the
  running engine stops it once instead of twice.
  [SDK#488](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/488) ·
  [SDK#487](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/487)
- **Local engine traffic stays on loopback** — RPC to a local KDF executable,
  and event streaming from any local engine, connect directly to loopback,
  ignoring proxy configuration and redirects.
  [SDK#472](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/472)
- **Prices from every source** — Binance quotes current prices and 24-hour
  changes only from pairs that trade, so a coin whose pairs are halted, such
  as KMD, is priced by the other repositories, and current-price lookups try
  every repository. CoinGecko current prices come from one batched
  `/simple/price` request, and a price CoinGecko last updated more than an
  hour ago is refused.
  [SDK#490](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/490) ·
  [SDK#491](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/491)

### Build inputs

- All seven targets pin KDF `v3.3.0-beta` (`bbe81f87` on KDF's `main`), which
  includes the Solana and Bitcoin/TRON LI.FI engine changes. Builds fetch the
  archives from `devbuilds.gleec.com`, with a mirror as fallback, and the
  build manifest pins one checksum per target. The bundled coins are frozen at
  `43c696e9`. Before an app release pins SDK `main`, verify all seven archives
  and the bundled catalog.
  [SDK#480](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/480) ·
  [SDK#481](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/481) ·
  [KDF#35](https://github.com/GLEECBTC/kdf-internal/pull/35) ·
  [KDF#49](https://github.com/GLEECBTC/kdf-internal/pull/49)

## 2026-10-28 — SDK 0.9.0 release preparation

Updated 13 November 2026 for the official KDF main build. The
[post-opening audit](docs/RC_0.9.0_CHANGELOG_AUDIT_2026-11-04.md) covers every
accepted change since release PR #416 opened at `22e14ac9`. The official-engine carry below follows that historical snapshot.

### Official engine carry — 13 November 2026

The release owner selected published KDF `main`
`f9632e0ec771668a6f21b37aede01a30110141cb` (`3.2.0-beta`) for wallet
0.10.0. This carries the reviewed manifest-only change from
[#433](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/433) onto SDK
main after #416. Both manifests and all seven archive checksum allowlists move
together; coins `cc8249e8`, RPC specs, package versions and runtime policy stay
unchanged. The KDF source comparison changes only `CHANGELOG.md`.

The [fresh artifact record](docs/KDF_ARTIFACTS_2026-11-13.json) records release
asset digests, downloaded mirror bytes, archive contents and native version.
Earlier qualification remains evidence for its stated revision. Create
`komodo_defi_sdk-v0.9.0` only on the validated SDK main merge; this preparation
does not publish a GitHub SDK release or any package to pub.dev.

### SDK 0.9.0 overview

SDK 0.9.0 adds KDF-executed routed swaps alongside the atomic order book,
including exact and Max quotes, durable recovery, explicit approval/funding
requirements and separate measured/provider-reported payouts. It adds GLEEC
and configured GRC-20 support to Trezor asset selection and fixes activation
strategy routing, market-data parsing and encrypted history-cache recovery.
Bundled coin files and icons now use verified, commit-addressed build inputs.

This is a candidate for the complete GitHub checkout/submodule distribution.
It is not a tag, published release or pub.dev publication. The previous
distribution commit is SDK 0.8.1 `a96398ba`; the latest published GitHub SDK
release remains 0.8.0. Do not describe the intervening preparation records as
published releases. See the [migration guide](docs/RELEASE_0.9.0.md) and
[release checklist](docs/RELEASE_0.9.0_CHECKLIST.md).

### Package versions

| Package | Previous checkout | Candidate |
| --- | --- | --- |
| `komodo_defi_sdk` | `0.8.1` | `0.9.0` |
| `komodo_defi_framework` | `0.6.1` | `0.7.0` |
| `komodo_defi_local_auth` | `0.6.1` | `0.7.0` |
| `komodo_defi_rpc_methods` | `0.7.0` | `0.8.0` |
| `komodo_defi_types` | `0.6.0` | `0.7.0` |
| `komodo_coins` | `0.4.0` | `0.5.0` |
| `komodo_coin_updates` | `2.1.1` | `2.2.0` |
| `komodo_cex_market_data` | `0.1.0+2` | `0.2.0` |
| `komodo_wallet_build_transformer` | `0.5.0` | `0.5.1` |
| `komodo_defi_harness` | `0.1.0` | `0.2.0` |
| `komodo_ui` | `0.3.3` | `0.3.4` |
| `komodo_legacy_wallet_migration` | `0.1.1` | `0.1.2` |
| `komodo_wallet_cli` | `0.6.0` | `0.6.1` |

Packages not listed retain their existing versions. Dependency-only releases
are `komodo_ui`, `komodo_legacy_wallet_migration` and `komodo_wallet_cli`.
The harness remains unpublished. All version constraints move together.

### Breaking changes and migration

- Custom `ICoinPaprikaProvider` implementations must implement `fetchTickers`;
  bulk-response coverage now controls spot-price/24h support. Market URLs can
  be absent. The provider cools down after a failed bulk request.
- Custom activation strategies use the role and custom-token hooks on
  `ProtocolActivationStrategy`. `BatchCapableActivator` no longer declares
  `supportsCustomTokenActivation`. Each asset must match one strategy.
- Custom `KomodoDefiAuth` / `IAuthService` implementations must provide
  `runWithSession<T>(AuthSessionContext expected, Future<T> Function() dispatch)`.
  It validates the original session before and after taking its engine lease,
  and holds that lease while the raw request is answered, for at most
  `dispatchLeaseTimeout`. A custom `IKdfOperations.resetHttpClient` must abort
  its requests in flight. See the
  [submission-ownership migration](docs/RELEASE_0.9.0.md#submission-ownership).
- Adopters of interim routed-swap branches must remove `guardMargin`,
  `defaultGuardMargin`, `maxSellFeeMargin`, `maxSellFundingMargin` and
  `nativeGasReserve`. Use complete KDF quotes, concrete execution amounts and
  the exact accepted minimum. `RoutedSwapFinished.received` and receipt amounts
  can be absent; provider reports are separate evidence, never a replacement
  for an unmeasured receipt. These APIs were not in SDK 0.8.1.

### Features and fixes

- **Build-log privacy** ([@CharlVS], [#434](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/434), [RC #435](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/435)) — failed GitHub API requests report whether authentication
  was used without printing authorization headers.

- **Trezor sign-in** ([@CharlVS], [#424](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/424), [RC #425](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/425)) — sign in to a "My Trezor" wallet file
  that has no saved record, in any letter case, after giving the record the
  Trezor policy. A software wallet with that name is never used. When the
  saved password cannot open the file, such as another app's in a shared
  KDF directory, the record gets its policy back and a new local wallet is
  registered under the next free "My Trezor N" name and remembered. A
  wallet opened here before is tried twice first, because desktop KDF
  reports any startup failure like a wrong password. Failed placeholder claims
  restore their prior policy. Sign-in completes only after device initialization
  succeeds and the active wallet can be read.

- **Cold-start recovery** ([@CharlVS], [#417](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/417), [RC #418](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/418)) — follow every in-flight history page
  instead of silently stopping after page 20. Wallet-session checks remain
  active throughout pagination, and a wallet change rejects the whole read.

- **EVM history** ([@CharlVS]) — preserve signed proxy movements on repeated
  fetches and
  cache reconciliation; route Ethereum Classic through its verified Blockscout
  deployment instead of the absent proxy endpoint. Debug builds fetch the same
  history as release builds.
- **Routed identity and ownership** ([@CharlVS]): never infer a started swap's
  UUID from matching amounts/minima in history. Missing task status remains an
  unconfirmed start. Bind cached handles, polling and asynchronous results to
  the authenticated runtime session; revoke them on sign-out, wallet switches
  and same-wallet reauthentication. Direct manager construction requires auth.
- **Routed offer ownership** ([@CharlVS], [#426](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/426), [RC #427](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/427), [#437](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/437), [RC #438](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/438)): an offer belongs to the wallet
  session that priced it, and so do its copies. `start` refuses any other
  offer with `AuthSessionChangedException` before sending anything: one priced
  before a sign-out, a wallet switch or same-wallet reauthentication, or one
  constructed directly or issued by another manager. Supported copies retain
  private issuance; callers cannot rebind an old offer to a new session.
  Equality is over the numbers alone: an issued offer equals the same offer
  constructed directly, which still cannot start.
- **Session-owned dispatch** ([@CharlVS], [#426](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/426), [RC #427](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/427), [#437](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/437), [RC #438](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/438)): `runWithSession` leases the engine
  until a raw submission request settles, for at most 10 seconds. Only engine
  stops, starts and transport resets wait for that lease, so identity reads
  never delay a start, recovering from a failed read never aborts one, and
  wallet switching cannot replace the engine beneath a request in flight.
  Past the bound, stopping the engine fails the unanswered request and resets
  the transport before a replacement engine can start, so a request the
  engine never answers cannot hold off sign-out. The remote and
  local-executable transport now honours that reset: it aborts its requests
  in flight, including one still connecting, as the native transport does.
  A stop holds the engine, so that transport gives up on a `stop` the engine
  never answers after 5 seconds, and a stop that fails still resets the
  transport. Routed starts recheck caller intent under the lease through
  `beforeDispatch`; failures before dispatch are rejections, while lost
  answers after dispatch remain unconfirmed and are never retried.
- **Melos generation** ([@CharlVS]): exclude conditional platform implementations
  and routed-swap part files from generated indexes. Refresh tracked indexes
  and Hive registrar imports so bootstrap produces compilable native/web code.
- **Routed swaps** ([@CharlVS], #389, #407): `KomodoDefiSdk.routedSwaps`
  owns following/recovery through durable UUIDs. Typed quote, start, status,
  cancel, history and supported-coins RPCs retain funding, locked-balance,
  approval, executed-route and terminal-error evidence.
- **Startup policy** ([@CharlVS], #407): optional `lifiProxyUrl` and validated
  `LifiIntegratorConfig` propagate through bootstrap, authentication and engine
  restarts. The SDK has no default commission. Proxy API keys stay server-side.
- **Activation** ([@CharlVS], #405, #407): configured GLEEC/GRC-20 Trezor
  assets are selectable; adding a token to an active GLEEC platform uses
  `enable_erc20`. Protocol, asset role and custom-token status select a single
  strategy. Degraded wallet identity retries without relying on manager reads.
- **History recovery** ([@CharlVS], #400, #401, #402): recover the asynchronous Hive close/delete race
  when rebuilding a refused box and require Hive CE 2.14 across affected storage users.
- **Market data** ([@CharlVS], #392, #393, #407): correct CoinGecko 24h fields,
  parse live CoinPaprika markets, share bulk ticker requests and isolate coin
  list tests from a live feed.
- **Performance** ([@CharlVS], #389): reuse verified session identity during
  balance/history/pubkey polling and cache multi-pair order-book depth for
  20 seconds. Dated fiat prices select a history-capable repository.
- **Native transports** ([@CharlVS], #389): retain typed non-200 KDF errors and
  decode native response text as UTF-8, including non-ASCII wallet names.
- **Frozen builds** ([@CharlVS], #407): verify pinned coin files and icons on
  download/cache reuse, reject extra cached icons, and request a rebuild after
  correcting copied assets. Runtime coin updates retain their own policy.

### Engine and build inputs

- The engine and build inputs were accepted with normal carry
  [`3b462904`](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/commit/3b4629048d8513af8f8a9d17a5cdf7eb5763d206)
  ([#430](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/430),
  [RC #431](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/431)). The session follow-ups
  ([#437](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/437),
  [RC #438](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/438)) changed no inputs, and the final coins roll
  ([#439](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/439),
  [RC #440](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/440)) changed only the coins. The build-log redaction
  ([#434](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/434),
  [RC #435](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/435)) changed no inputs; its carry is the frozen head
  [`bb5b4187`](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/commit/bb5b4187bf49f844c01672799b451b50a5b08808).
  Earlier `35f0bde` and `e40ac2f` preparation inputs are superseded by the
  following exact pins; their dated provenance remains historical evidence.
- KDF source: `f9632e0ec771668a6f21b37aede01a30110141cb` on `main`,
  engine `3.2.0-beta`, published as `v3.2.0-beta`. Only `CHANGELOG.md` differs
  from the preceding `a51d69a` pin. The [current artifact record](docs/KDF_ARTIFACTS_2026-11-13.json)
  records this build. The [3 November qualification](docs/KDF_ARTIFACTS_2026-11-03.json)
  retains the ten builds, 17 test jobs and retries for the previous exact pin.
- Bundled coins: `cc8249e85e54467bc2684c2712857711eab55fd2`;
  `update_commit_on_build: false`; runtime updates remain enabled. Adds TAR,
  TAR-segwit, TEL-BASE and Yenten (YTN), removes TEL-KRC20, updates TEL
  ERC-20/Polygon contracts/decimals, GLEEC/GRC-20 Trezor metadata, ARRR
  activation data, endpoints and verified icons. Sets L2 fee models for AVAX,
  ETH-BASE, MNT and MON, which KDF `a51d69a` uses to read the actual fee of a
  transaction; makes the fork-id signature version explicit for BCH, XEC, XRG
  and tBCH, and drops signature versions and decimals that matched KDF's
  defaults.
- Contract: specs `7c388ea7b91cb7c657435d416bc03e5349b46162`.
  Validation uses Flutter 3.41.4 / Dart 3.11.1; declared toolchain ranges stay
  unchanged. Source and archive identity are separate release evidence.
- The candidate source retains unconditional ERC-20 payment amount validation
  from the 0.9.7-1 engine security update; see the release checklist for the
  direct source comparison. Engine ancestry alone is not proof of parity.

### Testing and release preparation

- **Session-transition coverage** ([@CharlVS], [#428](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/428), [RC #429](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/429)) — expanded native and browser/WASM regressions for
  sign-out, wallet switching, same-wallet reauthentication, restore,
  registration and disposal. Tests cover issued/copied offers, caller intent
  revoked before dispatch and responses arriving after a session ends.
- **Reproducible input evidence** ([@CharlVS], [RC #431](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/431)) — recorded independent GitHub artifact digests, ZIP checks and ordinary-mirror
  byte comparisons for all seven archives, plus the frozen coin files/icons.
  Original failed jobs and passing retries remain in the dated provenance;
  test results describe their exact input, not publication approval.

### Limits and release gates

- **SDK availability:** `sdk.routedSwaps` exposes supported LI.FI quotes,
  cheapest/fastest ordering, exact/Max amounts, execution/approval progress,
  history, recovery and eligible cancellation without a feature opt-in.
  Remote engines must implement the pinned contract. The wallet's additional
  native-Max gas reserve is consumer policy, not an SDK default.
- **Wallet defaults:** Gleec Wallet 0.10.0 registers routed swaps by default.
  Its `LIFI_INTEGRATOR_ENABLED` setting controls commission configuration,
  not availability. The SDK does not own legal consent: ordinary wallet builds
  still require available wallet/LI.FI documents before routed Start, with
  `BYPASS_LEGAL_DOCUMENT_GATE=false` by default. Only the isolated manual RC
  preview has the recorded availability exception; unavailable terms never
  become acceptance records.
- **Capability scope:** the pinned routed contract uses LI.FI and eligible
  EVM assets and has no external-recipient parameter. Additional provider
  backends and routed hardware signing are not established by asset selection.
  Gleec hardware-wallet trading remains wallet-only, as in app 0.9.7-1.
  The wallet preserves its previous atomic EVM-token trading behavior and
  describes engine-managed allowance in the existing review. LI.FI retains
  its separate exact-approval/reset contract.
- **Release evidence:** KDF/spec/proxy review, final-head CI and signed consumer
  validation retain their checklist gates. The pinned `a51d69a` completed all
  ten platform builds and 17 test jobs. Older revisions' RC-only failure
  dispositions remain historical and do not describe this pin's result.
  Replay tests do not certify live execution, signed installation or legal
  approval; see the current [release checklist](docs/RELEASE_0.9.0_CHECKLIST.md).

**Review comparison:** [SDK 0.8.1 checkout to the frozen 0.9.0 candidate](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/compare/a96398ba9ae72efbe654de7c3edc0bfe2b05dda0...release-0.9.0).

## 2026-09-28 — SDK 0.8.1

### SDK 0.8.1 overview

A patch release of SDK 0.8.0. Its main fix is for the sandboxed macOS app,
which could not start KDF on a fresh install. `path_provider_foundation` 2.6.0
names `Library/Caches/<bundle id>` as the macOS temporary directory without
creating it, and the SDK wrote the KDF coins file there without creating it
either. The failure then reached the app as "Incorrect password or invalid
seed", because the no-auth start reported every KDF startup error as a
rejected wallet password.

It also stops early event-stream disconnects from escaping as uncaught errors,
and fixes Komodo price-feed and CoinPaprika price lookups.

There are no API changes and no migration from 0.8.0. The KDF binary pin, the
bundled coins configuration and the supported Dart/Flutter constraints are
unchanged.

### Package versions

| Package | Version |
| --- | --- |
| `komodo_defi_sdk` | `0.8.1` |
| `komodo_defi_local_auth` | `0.6.1` |
| `komodo_defi_framework` | `0.6.1` |

Other packages keep their SDK 0.8.0 versions. `komodo_cex_market_data` stays at
the unreleased `0.1.0+2`, whose section its entries below extend in place.

### Changes

#### `komodo_defi_sdk` - `v0.8.1`

 - **FIX**(streaming): stop a sign-out or a dropped event connection from
   raising an uncaught `KDF event connection was disconnected` error. The
   invalidation is now held until the caller sets an error or done handler,
   so watchers that subscribed late still fall back to polling
   ([#394](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/394)).
 - **CHORE**(deps): require `komodo_defi_framework` `^0.6.1` and
   `komodo_defi_local_auth` `^0.6.1`.

#### `komodo_defi_local_auth` - `v0.6.1`

 - **FIX**(auth): stop reporting a KDF start that sent no wallet password as an
   incorrect password. KDF's `initError` now means `incorrectPassword` only
   when a password was sent; otherwise it fails with `walletStartFailed`, as
   does an unrecognised startup result that used to throw `ArgumentError`.
   Every `walletStartFailed` carries `details['kdf_error']`; `spawnError` used
   the misspelt key `kdf_errosr`
   ([#396](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/396)).
 - **FIX**(auth): log the KDF startup result instead of `omitted`.

#### `komodo_defi_framework` - `v0.6.1`

 - **FIX**(macos): create the temporary directory before writing the KDF coins
   file ([#395](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/395)).
 - **FIX**(startup): report a KDF executable that could not be launched as
   `spawnError` instead of `initError`, and log the failure's type, cause and
   OS error code, never its message or a path
   ([#396](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/396)).

#### `komodo_cex_market_data` - `v0.1.0+2` (unreleased)

 - **FIX**(komodo-prices): request price-feed tickers updated within the last
   30 minutes instead of 10, so KMD stays in the response until the feed
   replaces it rather than falling through to the fallback providers
   ([#390](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/390)).
 - **FIX**(coinpaprika): return current prices and 24h changes for stablecoin
   quotes such as the default USDT, and parse ticker fields with a number in
   their name, such as `percent_change_24h`, which always came back as 0
   ([#391](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/391)).

## 2026-09-24 — SDK 0.8.0

### SDK 0.8.0 overview

This is the stable release preparation for the GitHub checkout/submodule
workflow. No tag, GitHub release or pub.dev publication is created by this PR.
The comparison baseline is the latest SDK tag,
[`komodo_defi_sdk-v0.4.0+3`](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/tree/komodo_defi_sdk-v0.4.0%2B3).
The 0.5.0, 0.6.0 and 0.7.0 sections below record earlier preparation milestones;
the September 5 and 9 candidates have been consolidated into this section.
Merge/cherry-pick copies and reverted NFT-filter changes are not separate items.

The release includes the wallet-identity and diagnostics/export changes listed
below, plus the earlier changes since that tag:

 - **FEAT**(wallet): TRON/TRC20, SIA and GRC20 support, legacy wallet migration,
   typed errors and manager APIs, message-signing address paths, custom-token
   validation and cleanup, and ETH-BASE asset support. See the
   [0.5.0 preparation](#2026-03-23--sdk-050-preparation) and
   [0.6.0 preparation](#2026-05-02--sdk-060-preparation) for package details.
 - **FEAT**(gasfree): KDF's activation-time provider configuration, four-state
   account status, maximum-send contract, wallet journal and trace recovery.
   Recovery preserves uncertain outcomes without automatic resubmission.
 - **PERF**(wallet): cached first-paint balances, durable transaction history,
   Tronscan/Blockscout providers, smaller software-HD gap scans, shared
   activation coordination, stream-first trading and reduced duplicate RPCs.
 - **FIX**(platforms): Wasm-safe parsing/interoperability, SSE readiness,
   Android 16 KB alignment, macOS artefact placement, market-data fallbacks,
   stable asset snapshots and icon handling. KDF provenance verification and
   the replay/measurement harness accompany these changes. Detailed GasFree,
   performance and build entries remain in the
   [0.7.0 preparation](#2026-09-01--sdk-070-preparation).

Adopters coming from the tagged SDK must also migrate the earlier GasFree,
activation-progress, SIA and asset-snapshot interfaces described in those
package entries. Read the [migration guide](docs/RELEASE_0.8.0.md) and
[release checklist](docs/RELEASE_0.8.0_CHECKLIST.md) before repinning a consumer.
The KDF binary pin and supported Dart/Flutter constraints are unchanged. The
bundled coins configuration moves to the POL rename on the coins repository's
`master` (`f766b261`), and `CoinSubClass.matic` is renamed to
`CoinSubClass.polygon` to match.

### Package versions

Packages with breaking API changes in this promotion: `komodo_defi_sdk`,
`komodo_defi_local_auth`, `komodo_defi_types`, `dragon_logs`. Earlier breaking
changes are described in the linked preparation history.

| Package | Stable version |
| --- | --- |
| `komodo_defi_sdk` | `0.8.0` |
| `komodo_defi_local_auth` | `0.6.0` |
| `komodo_defi_framework` | `0.6.0` |
| `komodo_defi_types` | `0.6.0` |
| `komodo_defi_rpc_methods` | `0.7.0` |
| `komodo_coin_updates` | `2.1.1` |
| `dragon_logs` | `3.0.0` |

Other versions remain unchanged. `komodo_coins` 0.4.0, `komodo_ui` 0.3.3,
`komodo_cex_market_data` 0.1.0+2 and `komodo_legacy_wallet_migration` 0.1.1
receive only stable workspace dependency constraints in this promotion; their
existing unreleased entries are extended in place.

### Changes

#### `komodo_defi_sdk` - `v0.8.0`

 - **SECURITY**(history): authenticate the transaction cache. Records were
   AES-CBC with no authentication tag, and the surrounding CRC-32 gave no
   integrity - CRC-32 is affine, so an edit could be corrected without knowing
   the seed, and the web backend writes no CRC at all. Records are now
   AES-256-GCM: an altered, truncated or relocated record fails its tag check
   and is dropped instead of decoding into plausible bytes. The key is
   re-derived under a new label, so a cache from a previous release is rejected
   at open and rebuilt from providers.
 - **BREAKING** **FEAT**(history): bound the persisted transaction cache and
   hide its metadata. Database keys are opaque keyed identifiers, and
   timestamps, wallet and asset scope and transaction IDs live inside the
   encrypted records. Retention defaults to 1,000 transactions per wallet and
   asset, 20,000 overall and 64 MiB, set through
   `KomodoDefiSdkConfig.transactionHistoryCachePolicy`. Storage reads return
   `CachedTransactionPage`, whose `cachedCount` counts retained rows rather
   than a provider total. The previous plaintext cache is deleted, never read
   or migrated.
 - **BREAKING** **FEAT**(auth): issue session contexts. Runtime work survives
   metadata and hash refreshes, while work from a replaced, signed-out or
   reauthenticated session is rejected. Sensitive writes still verify identity
   inside the persistence lock.
 - **BREAKING** **FEAT**(auth): make wallet creation and initial metadata
   persistence atomic. A name collision fails with a typed error, and an
   existing wallet requires an explicit login rather than being adopted.
 - **BREAKING** **FEAT**(assets): separate saved selection from runtime
   activation. Activation returns typed outcomes, and the host's policy applies
   before a restored session can activate anything.
 - **BREAKING** **FEAT**(wallet): prepare deletion against a reviewed wallet and
   recovery snapshot, recheck it under the submission lease, report busy while
   an outcome is being recorded, and retain unresolved GasFree recovery records
   after deletion.
 - **FIX**(wallet): restore the open-time orphaned-wallet sweep as a deletion
   backstop. The deletion-time purge stays the primary path, but in the store's
   degraded memory-only mode it throws and its failure is swallowed, so without
   the sweep a deleted wallet's encrypted history survived until ordinary
   eviction. The sweep fails open: an empty or throwing catalogue means "do not
   know", never "delete everything".
 - **FIX**(wallet): stop wallet deletion deadlocking when the history cache has
   not been opened yet. The deletion purge opened the cache while
   `deleteWallet` held the wallet catalog lock, and the open's orphaned-wallet
   sweep then listed wallets through that same non-reentrant lock. The sweep
   now runs after the open, lists wallets without holding the cache lock, and
   keeps history used since the open.
 - **FIX**(history): prune a reopened cache only once every row is indexed. A
   scope's recency lives on its latest row alone, so pruning batch by batch
   could evict a recently used wallet or asset under a smaller global limit.
 - **FIX**(activation): reject a restricted asset that KDF still has enabled
   instead of reporting it already active, in the shared coordinator and in
   warm or joined manager activation. A success is rechecked against the
   policy as each caller receives it, including a caller that joins a finished
   shared activation, so a restriction published before then fails it. A
   restriction that stops an activation now also fails the callers that joined
   it, which used to wait forever. Every withdrawal, including Tendermint and
   SIA withdrawals that skip activation, rechecks the restriction immediately
   before it broadcasts, so a consumer holding a progress event cannot
   broadcast after a restriction lands. Cached activation stays usable while
   the policy is loading or unavailable, unless a retained restriction covers
   the asset or its parent.
 - **FIX**(sdk): carry a shared pubkey fetch's and a shared activation's failure
   as a value. One future is handed to every caller joining the same in-flight
   work, and those callers do not share an error zone, because `retry()` runs
   each attempt inside its own `runZonedGuarded`. Dart will not deliver a
   future's error across that boundary: it reports the error as uncaught in the
   creating zone and leaves the cross-zone joiner waiting forever. Each caller
   now rethrows the outcome in its own zone.
 - **FIX**(history): decode the legacy `matic` `sub_class` name as
   `CoinSubClass.polygon`, so transaction history stored before the rename is
   not downgraded to `CoinSubClass.unknown`.
 - **FIX**(history): preserve verified wallet identity and active history streams
   during degraded same-wallet authentication events.
 - **FIX**(history): retain one wallet context across historical and live results
   so a wallet switch cannot carry the previous wallet's rows into the new stream.
 - **FIX**(history): recheck the wallet session synchronously before recording
   activation. On WebAssembly, an auth event can run after asynchronous
   validation completes and otherwise mark the replacement wallet activated.
 - **BREAKING** **FIX**(auth): `sdk.auth` metadata setters and atomic updates
   require the original `expectedWalletId`. Writes fail closed when identity
   cannot be verified or the active wallet changes. See the
   [local-auth migration guidance](packages/komodo_defi_local_auth/README.md#migrating-metadata-writes).
 - **FEAT**(security): add `SecurityManager.exportPrivateKeys`, exporting each
   offline-supported asset independently with concurrency limited to two.
 - **FIX**(security): report TRON/TRC20 private-key export as
   `unsupportedProtocol` until KDF supports `get_private_keys` for TRON.
   Both structured and strict export reject these protocols before issuing an
   RPC. Remove the active-key fallback, scalar/address derivation, HD metadata
   searches and direct PointyCastle dependency.
 - **SECURITY**(security): bind export capabilities to a verified wallet
   identity, the manager that issued them, and a source-owned authentication
   generation that revokes synchronously before an authentication transition.
 - **SECURITY**(diagnostics): keep RPC and startup diagnostics metadata-only,
   and redact secret-bearing diagnostic strings.
 - **FEAT**(diagnostics): version persisted diagnostic storage, clean up legacy
   records, and serialize writes and disposal behind stable native and browser
   snapshots.
 - **CHORE**(deps): require `komodo_defi_local_auth` `^0.6.0`,
   `komodo_defi_rpc_methods` `^0.7.0`, `komodo_defi_types` `^0.6.0`,
   `komodo_defi_framework` `^0.6.0` and `komodo_coin_updates`
   `^2.1.1`.
 - **TEST**(history): run wallet-race regressions in Chrome/WebAssembly in CI.
 - **TEST**(security): cover structured export, session invalidation and
   TRON/TRC20 rejection without RPC calls while retaining successful exports
   for supported assets in a mixed selection.

 - **FIX**(activation): bind completion and coordinator work to the originating
   wallet session, rejecting delayed results after a wallet switch (#376).
 - **FIX**(gasfree): apply acceptance and reconciliation atomically and keep
   browser recovery from discarding a live submission's journal record (#376).
 - **FIX**(gasfree): cancel local waits during disposal, drain journal writes
   before releasing submission ownership, and suppress detached relay/trace
   continuations while preserving unresolved outcomes for recovery (#377).

#### `komodo_defi_local_auth` - `v0.6.0`

 - **BREAKING** **FIX**(auth): require `expectedWalletId` on metadata setters
   and atomic updates, including custom auth implementations. Capture the
   original wallet identity before asynchronous work and forward it through
   every write. See [migration guidance](packages/komodo_defi_local_auth/README.md#migrating-metadata-writes).
 - **FIX**(auth): reject metadata writes when either identity lacks a verified
   public-key hash, preventing stale confirmations from reaching a different
   wallet recreated under the same name during an identity lookup outage.
 - **BREAKING** **FEAT**(auth): add `authGeneration` and `authGenerationChanges`
   to `KomodoDefiAuth` and the auth service interface. A capability holder can
   revoke synchronously as the generation advances, before an authentication
   transition completes; custom implementations must provide both members,
   transition state and
   the session invalidation/transition methods. See the
   [authentication lifecycle migration](packages/komodo_defi_local_auth/README.md#migrating-authentication-lifecycle).
 - **FIX**(auth): run sign-in, registration, sign-out, session restore and
   disposal through one serialized authentication transition, so a transition
   cannot interleave with another or with KDF lifecycle changes.
 - **BREAKING** **FEAT**(auth): add session contexts to `KomodoDefiAuth` and the
   auth service interface: `captureSessionContext`, `isSessionContextCurrent`,
   `ensureSessionContextCurrent`, `watchSessionContext` and
   `updateMetadataForSession`. A context survives metadata and identity
   refreshes but not a sign-out, a wallet switch or reauthentication.
   `AuthSessionContext`, `AuthSessionChangedException` and
   `AuthIdentityUnavailableException` are exported, and custom implementations
   must provide the new members. See the
   [migration guide](docs/RELEASE_0.8.0.md#wallet-identity-and-authentication).
 - **BREAKING** **FEAT**(auth): `register` and `registerStream` accept
   `initialMetadata`, saved with the new wallet's first record before it is
   published. A name that already exists fails with `walletAlreadyExists`
   instead of signing into that wallet.
 - **BREAKING** **FEAT**(auth): `deleteWallet` accepts a one-use
   `WalletDeletionPermit`. Once `requireWalletDeletionReview` installs a
   coordinator, deletion without a permit from `authorizeWalletDeletion` throws
   `WalletDeletionReviewRequiredException`. The permit's check runs against the
   fresh catalog record before the RPC, and the auth service's `deleteWallet`
   gains `beforeDelete` and `afterDelete`. See the
   [migration guide](docs/RELEASE_0.8.0.md#wallet-deletion-and-retained-recovery).
 - **FIX**(auth): serialize wallet creation, listing and deletion across local
   SDK instances and browser tabs with a catalog lock, and stored-user writes
   with a record lock; both are Web Locks in the browser. Stored users change
   through atomic read-modify-write updates. `onWalletDeletion` hooks run
   inside the deletion's catalog transaction, so a hook must not wait on
   `getUsers`, registration or another deletion.
 - **FEAT**(auth): stamp each stored wallet with an SDK-owned entry identity
   (`walletEntryIdMetadataKey`), renewed when the wallet is recreated, so a
   deletion review cannot apply to a replacement with the same name. Metadata
   updates cannot write that key.
 - **FIX**(auth): report a KDF outage during mnemonic retrieval as
   `apiConnectionError`, so callers can retry, without the failed RPC's text.

 - **CHORE**(deps): align workspace requirements with SDK 0.8.0:
   `komodo_defi_framework` `^0.6.0`, `komodo_defi_types` `^0.6.0`,
   `komodo_defi_rpc_methods` `^0.7.0`.
 - **CHORE**(deps): add `web` `^1.1.1` for the browser Web Locks.

#### `komodo_defi_framework` - `v0.6.0`

 - **CHORE**(coins): pin the bundled coins configuration to the POL rename on
   the coins repository's `master` (`f766b261`). It was pinned to the
   `config-generate/test-pol` branch while the rename was in review; the
   release ships the `master` commit.
 - **SECURITY**(diagnostics): omit request, configuration, response and
   exception bodies from native, remote, WASM, RPC-client and startup logging.
   Every message reaching `logStream` or an external log callback is sanitized
   to metadata first.
 - **FIX**(logging): contain a failing external log callback instead of letting
   it escape into the framework's own lifecycle.

 - **CHORE**(deps): align workspace requirements with SDK 0.8.0:
   `komodo_defi_types` `^0.6.0`, `komodo_defi_rpc_methods` `^0.7.0`,
   `komodo_coin_updates` `^2.1.1`.

#### `komodo_defi_types` - `v0.6.0`

 - **BREAKING**(coins): rename `CoinSubClass.matic` to `CoinSubClass.polygon`
   and return `POL` from its `ticker` and `iconTicker`, following the
   MATIC -> POL rename in the coins configuration. `formatted` ("Polygon") and
   `tokenStandardSuffix` ("PLG20") are unchanged, so `CoinSubClass.parse` now
   resolves "Polygon" by exact enum name and "POL" by exact ticker rather than
   by substring fallback — the latter previously resolved to the unsupported
   `CoinSubClass.slp`. The pre-rename "Matic" label still parses as
   `CoinSubClass.polygon`, so asset configs and custom tokens stored before the
   rename keep loading.
 - **FEAT**(private-keys): add the structured per-asset export result types used
   by `SecurityManager.exportPrivateKeys`, and carry `viewingKey` and
   `zDerivationPath` on private-key metadata. Coverage describes supported
   offline exports; TRON/TRC20 return `unsupportedProtocol`. Remove the
   active-address coverage, limited-coverage flag, separate signing-asset
   attribution, TRON opt-in and TRON-only failure categories from the
   unreleased export API.
 - **FEAT**(diagnostics): add `DiagnosticSanitizer` for metadata-only
   diagnostics, and expose the shared sensitive-field taxonomy through
   `SecurityUtils.isSensitiveDiagnosticKey`.
 - **SECURITY**(diagnostics): reduce every non-primitive value to `<redacted>`
   when censoring recursively, treat a non-string key as sensitive, and give
   key-bearing types a redacting `toString()`.

 - **CHORE**(deps): align workspace requirements with SDK 0.8.0:
   `komodo_defi_rpc_methods` `^0.7.0`.

#### `komodo_defi_rpc_methods` - `v0.7.0`

 - **REFACTOR**(wallet): remove the temporary typed `show_priv_key` and
   `account_balance_read` wrappers used by the removed TRON export workaround.
 - **SECURITY**(wallet): redact `toString()` on private-key requests, responses
   and key metadata, and preserve strict account/range semantics in
   `get_private_keys`.
 - **FEAT**(activation): add `DisableCoinRequest` for `disable_coin`, which
   disables a runtime asset without changing the wallet's saved selection.

 - **CHORE**(deps): align workspace requirements with SDK 0.8.0:
   `komodo_defi_types` `^0.6.0`.

#### `komodo_coin_updates` - `v2.1.1`

 - **SECURITY**(seed-nodes): keep the configured URL out of seed-node fetch
   failures by building the URI inside the same diagnostic boundary as transport
   and response parsing, and raising a dedicated failure type.

 - **CHORE**(deps): align workspace requirements with SDK 0.8.0:
   `komodo_defi_types` `^0.6.0`.

#### `dragon_logs` - `v3.0.0`

 - **BREAKING** **FEAT**(storage): `LogStorage.init` and `LoggerInterface.init`
   take `storageNamespace` and `purgeLegacy`, both interfaces gained `dispose`,
   and `FileLogStorage` is no longer a process-wide singleton. `DragonLogs.init`
   mirrors the new parameters and every API now fails closed before it runs.
 - **FEAT**(storage): version persisted storage by namespace and purge records
   written by an older, unversioned client before the new epoch is created.
 - **FEAT**(diagnostics): add `DragonLogs.writeRecord` for one caller-sanitized
   JSON object per line, without legacy message or metadata decoration.
 - **FIX**(storage): serialize appends, snapshots, migrations and disposal
   behind one queue and a cross-process lock, using Web Locks in the browser.
 - **FEAT**(export): `DragonLogs.clearLogs` also removes cached exports.
 - **FIX**(export): keep the artefacts of a running export out of that clear.
   Writing and sharing deliberately run outside the storage queue, so a clear
   could otherwise delete the snapshot being read or the file being shared.
 - **FIX**(export): share native export ownership across storage instances in
   one isolate using canonical paths, and serialize snapshot cleanup with clear.
   Retention survives disposal; concurrent shares use separate cache directories.
 - **FIX**(export): hold a Web Lock on each browser export snapshot, so a clear
   in another same-origin tab or worker skips it. The browser releases the lock
   if the owning context exits.
 - **FIX**(storage): order log files by the date in their names for retention
   and export. A name may carry any prefix, so lexical order could delete newer
   logs first and export them out of order.

## 2026-09-01 — SDK 0.7.0 preparation

Historical preparation milestone included in 0.8.0; this heading is not a
publication record. Detailed changes are retained here once.

### Changes

---

Packages with breaking changes:

 - [`komodo_defi_sdk` - `v0.7.0`](#komodo_defi_sdk---v070)
 - [`komodo_defi_types` - `v0.5.0`](#komodo_defi_types---v050)
 - [`komodo_defi_rpc_methods` - `v0.6.0`](#komodo_defi_rpc_methods---v060)
 - [`komodo_defi_framework` - `v0.5.0`](#komodo_defi_framework---v050)
 - [`komodo_wallet_build_transformer` - `v0.5.0`](#komodo_wallet_build_transformer---v050)
 - [`komodo_wallet_cli` - `v0.6.0`](#komodo_wallet_cli---v060)
 - [`komodo_coins` - `v0.4.0`](#komodo_coins---v040)

Packages with other changes:

 - [`komodo_defi_local_auth` - `v0.5.0`](#komodo_defi_local_auth---v050)
 - [`komodo_coin_updates` - `v2.1.0`](#komodo_coin_updates---v210)
 - [`komodo_ui` - `v0.3.3`](#komodo_ui---v033)
 - [`komodo_legacy_wallet_migration` - `v0.1.1`](#komodo_legacy_wallet_migration---v011)
 - [`komodo_cex_market_data` - `v0.1.0+2`](#komodo_cex_market_data---v0102)

---

#### `komodo_defi_sdk` - `v0.7.0`

> Note: This release has breaking GasFree activation and withdrawal behavior.

 - **BREAKING** **FEAT**(gasfree): derive token enrollment only from activated
   TRC20 `gasless.enabled` configuration and require an authoritative
   account-status check before custody balance or sends become available.
   Applications may amend normalized asset configuration before SDK parsing
   through `assetConfigTransform`.
 - **BREAKING** **FEAT**(gasfree): configure the documented
   `tron_gasless_provider` and per-token `gasless` fields during ordinary TRON
   activation. Remove runtime `gasless::configure`, its restart fallback, and
   the legacy V0/V1/bound compatibility contracts.
 - **BREAKING** **FEAT**(gasfree): adopt the required four-state account status
   contract (`available`, `pending_transfer`, `token_unsupported`, and
   `provider_unreachable`) with endpoint-typed provider, custody-address, and
   token-decimal errors.
 - **SECURITY**(gasfree): persist a wallet-scoped local `journalId` before
   submission, never serialize it to KDF, retain unknown outcomes without
   resubmitting, and migrate accepted records with a trace ID into trace
   recovery.
 - **FEAT**(gasfree): subscribe to `GASLESS_TRACE:<coin>` before submission,
   persist KDF's accepted `trace_id`, reconcile it once immediately, and follow
   matching success/error stream events. Restart and disconnect recovery use a
   one-shot `gasless::trace_status` request.
 - **BREAKING** **FIX**(gasfree): serialize only KDF's documented withdrawal and
   relay fields, report the actual Standard/GasFree submission rail, and obtain
   final fee and finality from trace status rather than preview metadata.
 - **FIX**(gasfree): treat account-status `max_withdrawable` as an advisory
   status value and delegate maximum sends to KDF with `max: true` and no
   amount.
 - **FIX**(gasfree): retain custody/recovery access during provider outages,
   preserve KDF-compatible Iguana, software-HD, and hardware-HD activation
   identities, preserve cross-page address perspectives, and expose final fee
   plus confirmation metadata without enabling resubmission.
 - **FIX**(pubkeys): migrate legacy address metadata conservatively so funded
   and previously used Standard addresses remain visible.
 - **FIX**(gasfree): keep KDF's fresh custody total distinct from provider
   spendability and Standard balances; remove external custody-balance and
   finality readers.
 - **FEAT**(activation): expose per-asset activation state through
   `activationStates`, `watchActivationStates` and `watchActivationStateOf`,
   and reach a terminal state on every path - a progress stream that never
   emits and never closes no longer strands the caller past its deadline.
 - **FEAT**(transaction-history): persist transaction history to disk. A coin's
   history is served from local storage on a cold start and the network walk
   that follows is a refresh rather than a first fetch. On by default, with
   unbounded retention; `KomodoDefiSdkConfig` gates it.
 - **FEAT**(transaction-history): add a Blockscout strategy so GLEEC and GRC-20
   report history instead of returning an empty list.
 - **FEAT**(balances): paint balances from local storage before activation
   completes, and keep the balance watcher alive across a transport blip or a
   degraded wallet identity rather than emitting nothing at all.
 - **PERF**(pubkeys): scale the HD address gap scan through `HdGapLimit` -
   3 addresses, or 1 on a newly generated wallet's first sign-in, against KDF's
   default of 20 - and skip the redundant post-activation scan. Hardware
   wallets keep the full gap of 20. Measured single-coin HD activation falls
   from 46.9s to roughly 13.1s.
 - **PERF**(auth): cut the identity RPCs issued on every sign-in and stop
   activation precaching from blocking first paint.
 - **FIX**(wallets): purge wallet-scoped caches - derived addresses, activation
   config, enabled assets, transaction history - inside `deleteWallet` via the
   new `KomodoDefiAuth.onWalletDeletion` hook, so deleting and immediately
   recreating a wallet cannot race a still-running purge.
 - **FIX**(balances): read cached public keys only after the undelivered
   wallet-switch check, so a balance cannot be painted from the previous wallet.
 - **FIX**(gasfree): discard an untraced pending transfer under a single lock,
   so a reservation belonging to an accepted transfer can no longer be stripped
   between the lookup and the removal.
 - **FIX**(deps): declare `meta`, which `activation_strategy_base.dart`
   imports, and the `flutter_test` and `plugin_platform_interface` dev
   dependencies the tests import. They resolved only through the workspace, so
   `dart pub publish` rejected the package.
 - **FIX**(deps): raise the `flutter_secure_storage` lower bound off the
   `10.0.0-beta.4` pre-release to `^10.0.0`. It already resolved to a stable
   10.x, and pub warns when a stable release depends on a pre-release.

#### `komodo_defi_types` - `v0.5.0`

> Note: This release has breaking GasFree withdrawal interfaces.

 - **BREAKING** **FEAT**(gasfree): align provider activation, fee preview,
   signed relay, submission, and receipt models with the final KDF contract.
 - **BREAKING** **FIX**(gasfree): obtain accepted trace identity and final fee
   from submission/trace status instead of preview or provider echoes.
 - **BREAKING** **FIX**(withdraw): enforce mutually exclusive explicit-amount
   and maximum request modes, omitting `amount` whenever `max` is true.
 - **SECURITY**(gasfree): persist only wallet-scoped journal and trace recovery
   data, never signed authorization material or provider credentials.
 - **FEAT**(gasfree): rename the local reservation identity to `journalId`;
   migrate trace-backed records and keep trace-less records outcome-unknown.
 - **BREAKING** **REFACTOR**(activation): remove `BatchActivationProgress`.
   Multi-asset progress is now tracked by the SDK's activation coordinator and
   surfaced as `AssetActivationState`; `ActivationProgress` itself is unchanged.
 - **FEAT**(activation): add `AssetActivationState` and `AssetActivationStatus`
   for per-asset activation state with a guaranteed terminal value.
 - **FEAT**(pubkeys): add `HdGapLimit`, which resolves the HD address gap to
   scan - 3 by default, 1 on a newly generated wallet's first sign-in, and the
   full 20 for hardware wallets.
 - **FIX**(transactions): make transaction identity and ordering stable enough
   to persist and re-read, so a stored history round-trips without duplicates.
 - **SECURITY**(logging): replace the log-censoring key list with a set that
   also covers authorization headers, bearer/API tokens, cookies and GasFree
   authorization material, and redact to `<redacted>` rather than a run of
   asterisks that leaked the value's length.
 - **FIX**(deps): declare the `flutter_test` dev dependency that
   `sia_protocol_test.dart` imports.
 - **CHORE**(analysis): drop two null assertions the analyzer proves are
   no-ops, which `dart pub publish` reports as warnings.

#### `komodo_defi_rpc_methods` - `v0.6.0`

> Note: This release has breaking GasFree relay response interfaces.

 - **BREAKING** **FEAT**(gasfree): adopt the final activation, four-state account
   status, signed relay, submission, and trace settlement contracts.
 - **FEAT**(gasfree): add typed `stream::gasless_trace::enable` success and
   error events for coin-scoped trace reconciliation.
 - **SECURITY**(gasfree): remove request/fingerprint/expected-authorization
   compatibility fields and reject undocumented relay generations.
 - **FIX**(gasfree): generate endpoint-scoped account, withdrawal, trace, and
   streaming exceptions from the pinned KDF Rust error enums.
 - **FIX**(gasfree): serialize maximum withdrawals with `max: true` and no
   `amount`, and serialize only documented GasFree withdrawal options.
 - **FEAT**(activation): send the HD address `gap_limit` on the wire for the
   activation methods that accept it, so callers can scan fewer addresses than
   KDF's default of 20.
 - **FEAT**(activation): add WebSocket expansion of EVM node entries, gated off
   on both web and native for this release: KDF `main` panics on a `wss://`
   reply that lands after the caller's timeout, so only HTTP nodes are sent.
 - **FIX**(requests): encode request bodies through a single encodable path so
   nested parameter objects serialize consistently.

#### `komodo_defi_framework` - `v0.5.0`

> Note: This release rolls the bundled KDF to the `3.1.0-beta` line.

 - **BREAKING** **BUILD**(kdf): pin the bundled artefact to KDF `main`
   `f3efd2ca10420f2982fa127dde84dcc17891f577` (`3.1.0-beta_f3efd2c`) for all
   seven native/WASM targets. This reprices EVM swap gas under the
   Amsterdam/Bogota fork rules and is visible in fee estimates.
 - **BREAKING** **BUILD**(kdf): require a full 40-character commit hash and
   declare `required_platforms`, so a partial or missing platform fails the
   build instead of shipping a stale artefact.
 - **SECURITY**(build): restrict bundled KDF sources to the official Devbuilds
   and Nebula mirrors. Keep `devbuilds.gleec.com` first for `main/` builds.
 - **FEAT**(streaming): add typed `GASLESS_TRACE` events and rework the web and
   IO event-stream transports around a single service lifecycle.
 - **FEAT**(config): allow an `IKdfOperations` implementation to be injected,
   and export `KdfExecutableFinder` and `KdfOperationsLocalExecutable` so a test
   harness can drive the real binary through the framework's own lifecycle.
 - **FIX**(android): align native LOAD segments to 16 KB pages (#355).
 - **SECURITY**(logging): stop logging full activation parameters, and suppress
   verbose RPC logging for GasFree requests, whose bodies carry provider
   credentials and signed authorization material.
 - **CHORE**(build): drop the committed `CMakeCache.txt`, `Makefile` and
   `cmake_install.cmake`. The cache recorded absolute paths from the machine
   that generated it, and CMake refuses to configure a directory whose cache
   came from elsewhere (#362).

#### `komodo_wallet_build_transformer` - `v0.5.0`

 - **BREAKING** **FEAT**(build): write and verify artefact provenance markers
   next to each extracted KDF artefact. A marker is authoritative only when it
   identifies the pinned commit, the downloaded archive, the extracted core
   artefact and the complete platform runtime set; legacy partial markers fail
   closed and force a re-fetch.
 - **FEAT**(build): support `require_full_commit_hash` and `required_platforms`
   in the API build config, so an incomplete pin fails the build.
 - **FIX**(build): discard the Rust proc-macro DLLs that KDF's Windows archive
   ships, which the owned-runtime guard otherwise rejected - failing every
   `flutter test` that runs the transformer.
 - **FIX**(assets): decide whether a platform asset needs recopying by
   comparing SHA-256 content rather than modification time, which a checkout or
   a restored cache can reorder.

#### `komodo_wallet_cli` - `v0.6.0`

 - **BREAKING** **FEAT**(update-api-config): default to the `main` branch of the
   private `GLEECBTC/kdf-internal` repository. `--source github` against it now
   needs a `--token` with read access.
 - **FEAT**(update-api-config): resolve short commit SHAs remotely and write
   only a full 40-character lowercase SHA; add `--strict` to require
   exact commit-matching artefacts, `--mirror-url` to pin the mirror, and a
   platform update scope that only lets `--platform all` change the pinned
   commit.
 - **FIX**(update-api-config): match a mirror listing's links by the artefact
   filename contract applied to the href's basename, so bare filenames,
   relative paths and absolute URLs all resolve alike.
 - **FIX**(update-api-config): keep an independently trusted checksum set
   unchanged when the pinned commit has not moved, rather than replacing it
   with whatever the current download calculated.

#### `komodo_defi_local_auth` - `v0.5.0`

 - **FEAT**(auth): add `KomodoDefiAuth.onWalletDeletion`, an awaited hook that
   runs inside `deleteWallet` after KDF and secure storage have forgotten the
   wallet but before the call returns. Wallet-scoped cache owners register here
   so deleting and immediately recreating the same wallet cannot race a
   still-running purge; the `walletDeletions` stream remains for passive
   observers.
 - **FIX**(auth): stop treating a transient transport failure as an
   authentication failure - a brief network drop no longer ends the session.
 - **FIX**(auth): resolve the deleted wallet's identity before deletion, since
   it cannot be recovered afterwards.
 - **FIX**(trezor): surface the device's own message in `TrezorException`
   instead of `GeneralErrorResponse.toString()`, which is deliberately reduced
   to its `error_type` to keep request payloads out of logs and so read as
   `GeneralErrorResponse(errorType: ...)` to the user. `error_data` is still
   never included.
 - **FIX**(storage): open Android secure storage with `resetOnError: false`, so
   a read failure surfaces instead of silently clearing stored credentials.
 - **FIX**(deps): raise the `flutter_secure_storage` lower bound off the
   `10.0.0-beta.4` pre-release to `^10.0.0`. It already resolved to a stable
   10.x, and pub warns when a stable release depends on a pre-release.

#### `komodo_coins` - `v0.4.0`

 - **BREAKING** **FIX**(assets): return `filteredAssets` as an ordered snapshot
   keyed by `AssetId` equality rather than the live `SplayTreeMap` behind the
   filter cache. The tree's comparator orders on `AssetId.toString()`, which
   omits the chain id and includes the parent, so lookups on it missed ids that
   were `==` to a stored key - every child-token id parsed without known
   parents, as `Transaction.fromJson` does. The returned map is now a stable,
   unmodifiable snapshot, so it is also safe to iterate across an await.
 - **PERF**(assets): memoise the filtered snapshot per strategy, invalidating it
   with the underlying cache. `filteredAssets` is on every `available` read.
 - **FIX**(tests): correct long-stale expectations - a `type: 'UTXO'` fixture is
   tagged `CoinSubClass.utxo`, not `smartChain`, since #244, and a custom token
   colliding with a bundled asset takes over its slot rather than being stored
   beside it under a renamed id.

#### `komodo_coin_updates` - `v2.1.0`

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

#### `komodo_ui` - `v0.3.3`

 - **FEAT**(withdraw): render GasFree fees - provider, transfer fee and optional
   account-activation fee - in `FeeInfoDisplay`.
 - **FEAT**(withdraw): parameterise the withdrawal amount field's labels so host
   applications can localise them, and rework its max/send-maximum controls to
   stay usable at large text scales.
 - **FIX**(addresses): correct address selection and formatting in the address
   select input and recipient/source fields.
 - **CHORE**(analysis): drop two null assertions the analyzer proves are
   no-ops, which `dart pub publish` reports as warnings.

#### `komodo_legacy_wallet_migration` - `v0.1.1`

 - **FIX**(android): open legacy encrypted shared preferences with
   `resetOnError: false`, so a read failure surfaces instead of silently
   clearing the legacy wallet data the migration exists to read.
 - **FIX**(deps): raise the `flutter_secure_storage` lower bound off the
   `10.0.0-beta.4` pre-release to `^10.0.0`. It already resolved to a stable
   10.x, and pub warns when a stable release depends on a pre-release.

#### `komodo_cex_market_data` - `v0.1.0+2`

 - **FIX**(deps): declare `collection`, which `id_resolution_strategy.dart`
   imports. It resolved only through the workspace, so `dart pub publish`
   rejected the package.
 - Update a dependency to the latest release.

## 2026-05-02 — SDK 0.6.0 preparation

Historical preparation milestone included in 0.8.0; this heading is not a
publication record. Detailed changes are retained here once.

### Changes

---

Packages with breaking changes:

 - [`komodo_defi_rpc_methods` - `v0.5.0`](#komodo_defi_rpc_methods---v050)
 - [`komodo_defi_sdk` - `v0.6.0`](#komodo_defi_sdk---v060)

Packages with other changes:

 - [`komodo_cex_market_data` - `v0.1.0+1`](#komodo_cex_market_data---v0101)
 - [`komodo_defi_framework` - `v0.4.1`](#komodo_defi_framework---v041)
 - [`komodo_defi_local_auth` - `v0.4.1`](#komodo_defi_local_auth---v041)
 - [`komodo_defi_types` - `v0.4.1`](#komodo_defi_types---v041)
 - [`komodo_legacy_wallet_migration` - `v0.1.0`](#komodo_legacy_wallet_migration---v010)
 - [`komodo_ui` - `v0.3.2`](#komodo_ui---v032)
 - [`komodo_wallet_build_transformer` - `v0.4.2`](#komodo_wallet_build_transformer---v042)
 - [`komodo_wallet_cli` - `v0.5.1`](#komodo_wallet_cli---v051)
 - [`komodo_coins` - `v0.3.2+1`](#komodo_coins---v0321)
 - [`komodo_coin_updates` - `v2.0.1`](#komodo_coin_updates---v201)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `komodo_coins` - `v0.3.2+1`
 - `komodo_coin_updates` - `v2.0.1`

---

#### `komodo_defi_rpc_methods` - `v0.5.0`

 - **FIX**(errors): preserve RPC method hints when parsing ambiguous KDF error responses (#342).
 - **FIX**(models): accept numeric JSON values encoded as either `int` or `num` across RPC models (#336).
 - **FEAT**(auth): add the RPC request and activation parameter support needed by legacy wallet migration.
 - **BREAKING** **FEAT**(sia): move SIA withdrawal handling onto hardened SIA-specific RPC models and namespace methods (#343).

#### `komodo_defi_sdk` - `v0.6.0`

 - **FIX**(activation): restore coordinated TRX activation and market-data lookup (#340).
 - **FIX**(explorers): support TRON explorer URL templates in SDK transaction flows (#338).
 - **FIX**(market-data): keep last-known spot prices available while rotating cache snapshots (#335).
 - **FEAT**(migration): add SDK integration for legacy wallet discovery, verification, import, and cleanup.
 - **FEAT**(balances): add balance recovery mode and richer fee information plumbing (#341).
 - **FEAT**(transaction-history): add a Tronscan strategy with address, cursor, and fixed-scale amount codecs (#339).
 - **BREAKING** **FEAT**(sia): route SIA activation and withdrawals through the hardened SIA strategy and RPC namespace (#343).

#### `komodo_legacy_wallet_migration` - `v0.1.0`

 - **FEAT**(migration): add legacy wallet discovery, metadata parsing, password verification, import, and cleanup utilities.
 - **FIX**(migration): use a PointyCastle-based Argon2 verifier for WASM compatibility.
 - **FIX**(migration): guard unsupported platforms and wait for KDF RPC readiness before migration work.

#### `komodo_cex_market_data` - `v0.1.0+1`

 - **FIX**(coingecko): add a failure cooldown to avoid repeated failing requests (#346).
 - **FIX**(tron): restore TRX market-data ID resolution and repository fallback behaviour (#340).
 - **FIX**(models): accept numeric API values encoded as either `int` or `num` (#336).

#### `komodo_defi_framework` - `v0.4.1`

 - **CHORE**(build): update bundled KDF to staging commit `52ba4f9` and use the TRON coins source for release builds.
 - **FIX**(config): carry TRON explorer URL support through bundled build configuration (#338).
 - **FIX**(web): harden numeric JS interop parsing for KDF responses (#336).
 - **FEAT**(migration): expose the framework hooks needed for legacy wallet migration.
 - **FEAT**(build): align build configuration with the balance recovery and fee-info release inputs (#341).

#### `komodo_defi_local_auth` - `v0.4.1`

 - **FIX**(auth,migration): wait for KDF RPC readiness and guard unsupported platforms during migration.
 - **FEAT**(migration): add local-auth integration for legacy wallet verification and import flows.

#### `komodo_defi_types` - `v0.4.1`

 - **FIX**(tron): support TRON explorer URL templates and correct TRC20 badge classification (#338, #344).
 - **FIX**(models): accept numeric JSON values encoded as either `int` or `num` (#336).
 - **FEAT**(migration): add auth error and wallet metadata types used by legacy wallet migration.
 - **FEAT**(fees): expose richer fee information for balance recovery flows (#341).
 - **FEAT**(transaction-history): add strategy metadata needed by the Tronscan history provider (#339).

#### `komodo_ui` - `v0.3.2`

 - **FIX**(asset-icons): avoid duplicate icon precache requests (#345).
 - **FIX**(asset-icons): show the correct TRC20 chain badge (#344).
 - **FEAT**(fees): display richer fee information from SDK balance recovery flows (#341).

#### `komodo_wallet_build_transformer` - `v0.4.2`

 - **FIX**(github): accept numeric GitHub API values encoded as either `int` or `num` (#336).
 - **FEAT**(build): support the build inputs needed by balance recovery and fee-info updates (#341).

#### `komodo_wallet_cli` - `v0.5.1`

 - **FEAT**(build): update API config tooling for the balance recovery and fee-info release inputs (#341).


## 2026-03-23 — SDK 0.5.0 preparation

Historical preparation milestone included in 0.8.0; this heading is not a
publication record. Detailed changes are retained here once.

### Changes

---

Packages with breaking changes:

 - [`komodo_cex_market_data` - `v0.1.0`](#komodo_cex_market_data---v010)
 - [`komodo_coin_updates` - `v2.0.0`](#komodo_coin_updates---v200)
 - [`komodo_defi_framework` - `v0.4.0`](#komodo_defi_framework---v040)
 - [`komodo_defi_local_auth` - `v0.4.0`](#komodo_defi_local_auth---v040)
 - [`komodo_defi_rpc_methods` - `v0.4.0`](#komodo_defi_rpc_methods---v040)
 - [`komodo_defi_sdk` - `v0.5.0`](#komodo_defi_sdk---v050)
 - [`komodo_defi_types` - `v0.4.0`](#komodo_defi_types---v040)
 - [`komodo_wallet_cli` - `v0.5.0`](#komodo_wallet_cli---v050)

Packages with other changes:

 - [`dragon_charts_flutter` - `v0.1.1-dev.4`](#dragon_charts_flutter---v011-dev4)
 - [`dragon_logs` - `v2.0.1`](#dragon_logs---v201)
 - [`komodo_coins` - `v0.3.2`](#komodo_coins---v032)
 - [`komodo_ui` - `v0.3.1`](#komodo_ui---v031)
 - [`komodo_wallet_build_transformer` - `v0.4.1`](#komodo_wallet_build_transformer---v041)

---

#### `komodo_cex_market_data` - `v0.1.0`

 - **PERF**(logs): reduce market metrics log verbosity and duplication (#223).
 - **FIX**(sdk): close balance and pubkey subscriptions on auth state changes (#232).
 - **FIX**(binance): use the per-coin supported quote currency list instead of the global cache (#224).
 - **FEAT**(cex-market-data): add CoinPaprika API provider as a fallback option (#215).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_coin_updates` - `v2.0.0`

 - **PERF**(logs): reduce market metrics log verbosity and duplication (#223).
 - **FIX**(startup): handle 6133 seed fallback and invalid configs (#318).
 - **FIX**(config): loosen types for `needsTransform` checks and fix `lightwalletservers` typing.
 - **FIX**(config): add SSL-only transforms for native platforms.
 - **FIX**(sdk): close balance and pubkey subscriptions on auth state changes (#232).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FEAT**(coins): add TRON/TRC20-aware config and storage handling (#316).
 - **FEAT**(sdk): add token safety and fee support helpers for custom-token flows (#319).
 - **FEAT**(message-signing): add `AddressPath` support and refactor Asset/PubkeyInfo usage (#231).
 - **FEAT**(coin-config): add custom token support to coin config manager (#225).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_defi_framework` - `v0.4.0`

 - **REFACTOR**(macos): streamline KDF binary placement and update the signing flow (#247).
 - **CHORE**(framework): upgrade bundled KDF and coins references for the 3.0.0-beta preview and latest coins roll (#317, #331).
 - **FIX**(streaming): gate enable_* calls on a real SSE first-byte event (#332).
 - **FIX**(auth): add mutex-protected atomic metadata updates (#328).
 - **FIX**(startup): handle 6133 seed fallback and invalid configs (#318).
 - **FIX**(web): improve WASM JS interop bindings (#315).
 - **FIX**(web): complete WASM-safe SDK interop cleanup (#313).
 - **FIX**(build): reformat build config and normalize API source URLs (#301).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FIX**(auth): store bip39 compatibility regardless of wallet type (#216).
 - **FIX**(build): rename the transformer marker to `assets/transformer_invoker.txt`, update pubspec/README references, and remove the old dotfile exception.
 - **FEAT**(sdk): add token safety and fee support helpers (#319).
 - **FEAT**(sdk): add typed error plumbing, trading-stream foundations, and activation refactoring (#312).
 - **FEAT**: add support for ETH-BASE and derived assets (#254).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_defi_local_auth` - `v0.4.0`

 - **FIX**(test): add missing `updateActiveUserMetadataKey` coverage to the fake auth service (#330).
 - **FIX**(auth): add mutex-protected atomic metadata updates (#328).
 - **FIX**(auth): store bip39 compatibility regardless of wallet type (#216).
 - **FEAT**(sdk): add typed error handling, trading streams, and activation refactoring foundations (#312).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_defi_rpc_methods` - `v0.4.0`

 - **FIX**(sdk): close balance and pubkey subscriptions on auth state changes (#232).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FEAT**(errors): add generated MM2 exception models and richer task error details (#312).
 - **FEAT**(wallet): extend HD wallet, password change, delete-wallet, and Trezor RPC shapes (#312).
 - **FEAT**(coins): add TRON/TRC20 activation parameters and withdrawal request support (#316).
 - **FEAT**(message-signing): add `AddressPath` type and refactor to use Asset/PubkeyInfo (#231).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_defi_sdk` - `v0.5.0`

 - **FIX**(streaming): gate enable_* calls on a real SSE first-byte event (#332).
 - **FIX**(withdrawals): remove the duplicate `executeWithdrawal` path (#322).
 - **FIX**(sdk): expose custom token cleanup hooks (#321).
 - **FIX**(build): keep zcash params pointed at official z.cash and align API source inputs (#301).
 - **FIX**(sdk): close balance and pubkey subscriptions on auth state changes (#232).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FIX**(custom-token-import): refresh asset lists on import and use lowercase identifiers for custom token import (#220).
 - **PERF**(streaming): expose managed `orderbook`, `swap_status`, and `order_status` subscriptions for stream-first trading refresh flows (#312, #262).
 - **PERF**(rpc): add in-flight and short-lived result caches for `trade_preimage`, `max_taker_vol`, `max_maker_vol`, and `min_trading_vol` (#262).
 - **PERF**(bridge): dedupe bridge orderbook depth requests, add taker preimage cache parity, and reduce validation retry fan-out (#262).
 - **PERF**(polling): reduce recurring `my_recent_swaps` payload size, slow swaps and orders polling away from active DEX routes, and keep minute-level balance sweeping as fallback only when live watchers are unavailable (#262).
 - **FEAT**(sdk): add SIA activation and withdrawal support (#320).
 - **FEAT**(sdk): add token safety checks, fee helpers, and custom-token cleanup hooks (#319, #321).
 - **FEAT**(coins): add TRON/TRC20 activation support, protocol wiring, and withdrawal coverage (#316).
 - **FEAT**(sdk): add asset, balance, and transaction-history manager interfaces (#314).
 - **FEAT**(sdk): add typed error mapping, trading-manager support, and activation/withdrawal refactoring foundations (#312).
 - **FEAT**(activation): integrate `ActivatedAssetsCache` to optimize asset activation checks.
 - **FEAT**(activation): add subclass token activation strategies and GRC routing for derived assets.
 - **FEAT**: add support for ETH-BASE and derived assets (#254).
 - **FEAT**(message-signing): add `AddressPath` type and refactor to use Asset/PubkeyInfo (#231).
 - **FEAT**(coin-config): add custom token support to coin config manager (#225).
 - **FEAT**(cex-market-data): add CoinPaprika API provider as a fallback option (#215).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_defi_types` - `v0.4.0`

 - **FIX**(types): use reified generics in JSON traversal for WASM and minified builds (#329).
 - **FIX**(startup): handle 6133 seed fallback and invalid configs (#318).
 - **FIX**(asset-tagging): correct UTXO coins incorrectly tagged as Smart Chain (#244).
 - **FIX**(sdk): close balance and pubkey subscriptions on auth state changes (#232).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FIX**(custom-token-import): refresh asset lists on import and use lowercase identifiers for custom token import (#220).
 - **FEAT**(sdk): add token safety helpers and custom token exceptions (#319).
 - **FEAT**(coins): add TRON/TRC20 protocols, protocol-type utilities, and derived-asset routing (#316).
 - **FEAT**(sdk): add typed error support, updated activation progress, and refreshed withdrawal/fee types (#312).
 - **FEAT**: add support for ETH-BASE and derived assets (#254).
 - **FEAT**(coin-config): add custom token support to coin config manager (#225).
 - **FEAT**(types): add parent display-name suffixes via subclasses (#213).
 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `komodo_wallet_cli` - `v0.5.0`

 - **BREAKING** **FIX**(rpc): minimise RPC usage with comprehensive caching and streaming support (#262).

#### `dragon_charts_flutter` - `v0.1.1-dev.4`

 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FEAT**: add configurable sparkline baseline (#248).

#### `dragon_logs` - `v2.0.1`

 - **FIX**(web): improve WASM JS interop bindings (#315).
 - **FIX**(zhltc): zhltc activation fixes (#227).

#### `komodo_coins` - `v0.3.2`

 - **PERF**(logs): reduce market metrics log verbosity and duplication (#223).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FEAT**(coin-config): add custom token support to coin config manager (#225).

#### `komodo_ui` - `v0.3.1`

 - **FIX**(ui): detect asset icon precache failures (#326).
 - **FIX**(zhltc): zhltc activation fixes (#227).
 - **FIX**(custom-token-import): refresh asset lists on import and use lowercase identifiers for custom token import (#220).
 - **FEAT**(coins): add TRON and TRC20 support (#316).
 - **FEAT**(sdk): add typed error handling, trading streams, and activation refactoring foundations (#312).

#### `komodo_wallet_build_transformer` - `v0.4.1`

 - **FIX**(build): keep zcash params pointed at official z.cash and align API source inputs (#301).
 - **FIX**(build): rename the transformer marker to `assets/transformer_invoker.txt`, update pubspec/README references, and remove the old dotfile exception.
 - **FEAT**(build): refresh GitHub asset downloading and typed build-transform plumbing for the new SDK generation flow (#312).


## 2025-08-25

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`komodo_defi_types` - `v0.3.2+1`](#komodo_defi_types---v0321)
 - [`komodo_wallet_cli` - `v0.4.0+1`](#komodo_wallet_cli---v0401)
 - [`komodo_ui` - `v0.3.0+3`](#komodo_ui---v0303)
 - [`komodo_defi_sdk` - `v0.4.0+3`](#komodo_defi_sdk---v0403)
 - [`komodo_defi_rpc_methods` - `v0.3.1+1`](#komodo_defi_rpc_methods---v0311)
 - [`komodo_defi_local_auth` - `v0.3.1+2`](#komodo_defi_local_auth---v0312)
 - [`komodo_defi_framework` - `v0.3.1+2`](#komodo_defi_framework---v0312)
 - [`komodo_coins` - `v0.3.1+2`](#komodo_coins---v0312)
 - [`komodo_coin_updates` - `v1.1.1`](#komodo_coin_updates---v111)
 - [`komodo_cex_market_data` - `v0.0.3+1`](#komodo_cex_market_data---v0031)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `komodo_ui` - `v0.3.0+3`
 - `komodo_defi_sdk` - `v0.4.0+3`
 - `komodo_defi_rpc_methods` - `v0.3.1+1`
 - `komodo_defi_local_auth` - `v0.3.1+2`
 - `komodo_defi_framework` - `v0.3.1+2`
 - `komodo_coins` - `v0.3.1+2`
 - `komodo_coin_updates` - `v1.1.1`
 - `komodo_cex_market_data` - `v0.0.3+1`

---

#### `komodo_defi_types` - `v0.3.2+1`

 - **DOCS**(komodo_defi_types): update CHANGELOG for 0.3.2 with pub submission fix.

#### `komodo_wallet_cli` - `v0.4.0+1`

 - **REFACTOR**(komodo_wallet_cli): replace print() with stdout/stderr and improve logging.


## 2025-08-25

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`komodo_coins` - `v0.3.1+1`](#komodo_coins---v0311)
 - [`komodo_defi_sdk` - `v0.4.0+2`](#komodo_defi_sdk---v0402)
 - [`komodo_defi_framework` - `v0.3.1+1`](#komodo_defi_framework---v0311)
 - [`komodo_defi_local_auth` - `v0.3.1+1`](#komodo_defi_local_auth---v0311)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `komodo_defi_sdk` - `v0.4.0+2`
 - `komodo_defi_framework` - `v0.3.1+1`
 - `komodo_defi_local_auth` - `v0.3.1+1`

---

#### `komodo_coins` - `v0.3.1+1`

 - **FIX**: add missing deps.


## 2025-08-25

### Changes

---

Packages with breaking changes:

 - There are no breaking changes in this release.

Packages with other changes:

 - [`komodo_defi_sdk` - `v0.4.0+1`](#komodo_defi_sdk---v0401)

---

#### `komodo_defi_sdk` - `v0.4.0+1`

 - **FIX**: add missing dependency.


## 2025-08-25

### Changes

---

Packages with breaking changes:

 - [`dragon_charts_flutter` - `v0.1.1-dev.3`](#dragon_charts_flutter---v011-dev3)
 - [`dragon_logs` - `v2.0.0`](#dragon_logs---v200)
 - [`komodo_defi_sdk` - `v0.4.0`](#komodo_defi_sdk---v040)
 - [`komodo_wallet_build_transformer` - `v0.4.0`](#komodo_wallet_build_transformer---v040)
 - [`komodo_wallet_cli` - `v0.4.0`](#komodo_wallet_cli---v040)

Packages with other changes:

 - [`komodo_cex_market_data` - `v0.0.3`](#komodo_cex_market_data---v003)
 - [`komodo_coin_updates` - `v1.1.0`](#komodo_coin_updates---v110)
 - [`komodo_coins` - `v0.3.1`](#komodo_coins---v031)
 - [`komodo_defi_framework` - `v0.3.1`](#komodo_defi_framework---v031)
 - [`komodo_defi_local_auth` - `v0.3.1`](#komodo_defi_local_auth---v031)
 - [`komodo_defi_rpc_methods` - `v0.3.1`](#komodo_defi_rpc_methods---v031)
 - [`komodo_defi_types` - `v0.3.1`](#komodo_defi_types---v031)
 - [`komodo_ui` - `v0.3.0+2`](#komodo_ui---v0302)

Packages with dependency updates only:

> Packages listed below depend on other packages in this workspace that have had changes. Their versions have been incremented to bump the minimum dependency versions of the packages they depend upon in this project.

 - `komodo_ui` - `v0.3.0+2`

---

#### `dragon_charts_flutter` - `v0.1.1-dev.3`

 - **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `dragon_logs` - `v2.0.0`

 - **FIX**(deps): misc deps fixes.
 - **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_defi_sdk` - `v0.4.0`

 - **FIX**(cex-market-data): coingecko ohlc parsing (#203).
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).
 - **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_wallet_build_transformer` - `v0.4.0`

 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).
 - **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_wallet_cli` - `v0.4.0`

 - **FIX**(pub): add non-generic description.
 - **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_cex_market_data` - `v0.0.3`

 - **FIX**(cex-market-data): coingecko ohlc parsing (#203).
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

#### `komodo_coin_updates` - `v1.1.0`

 - **FIX**(deps): misc deps fixes.
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

#### `komodo_coins` - `v0.3.1`

 - **FIX**: pub submission errors.
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

#### `komodo_defi_framework` - `v0.3.1`

 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

#### `komodo_defi_local_auth` - `v0.3.1`

 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

#### `komodo_defi_rpc_methods` - `v0.3.1`

 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).

#### `komodo_defi_types` - `v0.3.1`

 - **FIX**: pub submission errors.
 - **FIX**(deps): resolve deps error.
 - **FEAT**(coin-updates): integrate komodo_coin_updates into komodo_coins (#190).


## 2025-08-21

### Changes

---

Packages with breaking changes:

- [`dragon_charts_flutter` - `v0.1.1-dev.2`](#dragon_charts_flutter---v011-dev2)
- [`dragon_logs` - `v1.2.1`](#dragon_logs---v121)
- [`komodo_coin_updates` - `v1.0.1`](#komodo_coin_updates---v101)
- [`komodo_coins` - `v0.3.0+1`](#komodo_coins---v0301)
- [`komodo_defi_framework` - `v0.3.0+1`](#komodo_defi_framework---v0301)
- [`komodo_defi_local_auth` - `v0.3.0+1`](#komodo_defi_local_auth---v0301)
- [`komodo_defi_rpc_methods` - `v0.3.0+1`](#komodo_defi_rpc_methods---v0301)
- [`komodo_defi_sdk` - `v0.3.0+1`](#komodo_defi_sdk---v0301)
- [`komodo_defi_types` - `v0.3.0+2`](#komodo_defi_types---v0302)
- [`komodo_symbol_converter` - `v0.3.0+1`](#komodo_symbol_converter---v0301)
- [`komodo_ui` - `v0.3.0+1`](#komodo_ui---v0301)
- [`komodo_wallet_build_transformer` - `v0.3.0+1`](#komodo_wallet_build_transformer---v0301)
- [`komodo_wallet_cli` - `v0.3.0+1`](#komodo_wallet_cli---v0301)

Packages with other changes:

- [`komodo_cex_market_data` - `v0.0.2+1`](#komodo_cex_market_data---v0021)

---

#### `dragon_charts_flutter` - `v0.1.1-dev.2`

- **FEAT**(rpc): trading-related RPCs/types (#191).
- **FEAT**(auth): poll trezor connection status and sign out when disconnected (#126).
- **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `dragon_logs` - `v1.2.1`

- **FIX**(deps): misc deps fixes.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FEAT**(rpc): trading-related RPCs/types (#191).
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
- **BREAKING** **FEAT**: add dragon_logs package with Wasm-compatible logging.
- **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_coin_updates` - `v1.0.1`

- **FIX**(deps): misc deps fixes.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FEAT**(seed): update seed node format (#87).
- **FEAT**: add configurable seed node system with remote fetching (#85).
- **FEAT**: runtime coin updates (#38).
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).

#### `komodo_coins` - `v0.3.0+1`

- **REFACTOR**(types): Restructure type packages.
- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**: pub submission errors.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**(ui): resolve stale asset balance widget.
- **FIX**: remove obsolete coins transformer.
- **FIX**: revert ETH coins config migration transformer.
- **FIX**: breaking tendermint config changes and build transformer not using branch-specific content URL for non-master branches (#55).
- **FEAT**: offline private key export (#160).
- **FEAT**(pubkey): add streamed new address API with Trezor confirmations (#123).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**: add configurable seed node system with remote fetching (#85).
- **FEAT**: nft enable RPC and activation params (#39).
- **FEAT**(dev): Install `melos`.
- **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
- **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.

#### `komodo_defi_framework` - `v0.3.0+1`

- **REFACTOR**(types): Restructure type packages.
- **REFACTOR**(komodo_defi_framework): add static, global log verbosity flag (#41).
- **PERF**: migrate packages to Dart workspace.
- **PERF**: migrate packages to Dart workspace".
- **FIX**(rpc-password-generator): update password validation to match KDF password policy (#58).
- **FIX**(komodo-defi-framework): export coin icons (#8).
- **FIX**: resolve bug with dispose logic.
- **FIX**: stop KDF when disposed.
- **FIX**: SIA support.
- **FIX**(kdf_operations): reduce wasm log verbosity in release mode (#11).
- **FIX**: kdf hashes.
- **FIX**(auth_service): hd wallet registration deadlock (#12).
- **FIX**: revert ETH coins config migration transformer.
- **FIX**(kdf): enable p2p in noAuth mode (#86).
- **FIX**(kdf-wasm-ops): response type conversion and migrate to js_interop (#14).
- **FIX**: Fix breaking dependency upgrades.
- **FIX**(debugging): Avoid unnecessary exceptions.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**(withdrawal-manager): use legacy RPCs for tendermint withdrawals (#57).
- **FIX**: breaking tendermint config changes and build transformer not using branch-specific content URL for non-master branches (#55).
- **FIX**(auth_service): legacy wallet bip39 validation (#18).
- **FIX**(native-auth-ops): remove exceptions from logs in KDF restart function (#45).
- **FIX**(kdf): Rebuild KDF checksums.
- **FIX**(wasm-ops): fix example app login by improving JS call error handling (#185).
- **FIX**(komodo-defi-framework): normalise kdf startup process between native and wasm (#7).
- **FIX**(kdf): Update KDF for HD withdrawal bug.
- **FIX**(bug): Fix JSON list parsing.
- **FIX**(build): update config format.
- **FIX**(native-ops): mobile kdf startup config requires dbdir parameter (#35).
- **FIX**(build_transformer): npm error when building without `package.json` (#3).
- **FIX**(local-exe-ops): local executable startup and registration (#33).
- **FIX**(example): encrypted seed import (#16).
- **FIX**(transaction-history): EVM StackOverflow exception (#30).
- **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
- **FEAT**(build): Add regex support for KDF download.
- **FEAT**(sdk): Balance manager WIP.
- **FEAT**(builds): Add regex pattern support for KDF download.
- **FEAT**(dev): Install `melos`.
- **FEAT**(auth): Add update password feature.
- **FEAT**(auth): Implement new exceptions for update password RPC.
- **FEAT**(withdraw): add ibc source channel parameter (#63).
- **FEAT**(operations): update KDF operations interface and implementations.
- **FEAT**: add configurable seed node system with remote fetching (#85).
- **FEAT**(sdk): add trezor support via RPC and SDK wrappers (#77).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**(seed): update seed node format (#87).
- **FEAT**: offline private key export (#160).
- **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
- **BUG**(windows): Fix incompatibility between Nvidia Windows drivers and Rust.
- **BUG**(wasm): remove validation for legacy methods.
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).

#### `komodo_defi_local_auth` - `v0.3.0+1`

- **REFACTOR**(types): Restructure type packages.
- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**(local_auth): ensure kdf running before wallet deletion (#118).
- **FIX**: resolve bug with dispose logic.
- **FIX**(pubkey-strategy): use new PrivateKeyPolicy constructors for checks (#97).
- **FIX**(activation): eth PrivateKeyPolicy enum breaking changes (#96).
- **FIX**(auth): allow custom seeds for legacy wallets (#95).
- **FIX**(withdrawal-manager): use legacy RPCs for tendermint withdrawals (#57).
- **FIX**(auth): Translate KDF errors to auth errors.
- **FIX**(native-auth-ops): remove exceptions from logs in KDF restart function (#45).
- **FIX**(native-ops): mobile kdf startup config requires dbdir parameter (#35).
- **FIX**(local-exe-ops): local executable startup and registration (#33).
- **FIX**(transaction-storage): transaction streaming errors and hanging due to storage error (#28).
- **FIX**(auth_service): legacy wallet bip39 validation (#18).
- **FIX**(auth_service): hd wallet registration deadlock (#12).
- **FEAT**(rpc): trading-related RPCs/types (#191).
- **FEAT**(auth): poll trezor connection status and sign out when disconnected (#126).
- **FEAT**: offline private key export (#160).
- **FEAT**(seed): update seed node format (#87).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**(sdk): add trezor support via RPC and SDK wrappers (#77).
- **FEAT**: add configurable seed node system with remote fetching (#85).
- **FEAT**(auth): allow weak password in auth options (#54).
- **FEAT**(auth): Implement new exceptions for update password RPC.
- **FEAT**(auth): Add update password feature.
- **FEAT**(auth): enhance local authentication and secure storage.
- **FEAT**(dev): Install `melos`.
- **FEAT**(sdk): Balance manager WIP.
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.

#### `komodo_defi_rpc_methods` - `v0.3.0+1`

- **REFACTOR**(tx history): Fix misrepresented fees field.
- **REFACTOR**: improve code quality and documentation.
- **REFACTOR**(types): Restructure type packages.
- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**(rpc): Remove flutter dependency from RPC package.
- **FIX**(activation): eth PrivateKeyPolicy enum breaking changes (#96).
- **FIX**(withdraw): revert temporary IBC channel type changes (#136).
- **FIX**(activation): Fix eth activation parsing exception.
- **FIX**(debugging): Avoid unnecessary exceptions.
- **FEAT**(rpc): support max_connected on activation (#149).
- **FEAT**(pubkey): add streamed new address API with Trezor confirmations (#123).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**(rpc): trading-related RPCs/types (#191).
- **FEAT**(sdk): add trezor support via RPC and SDK wrappers (#77).
- **FEAT**(auth): poll trezor connection status and sign out when disconnected (#126).
- **FEAT**(withdraw): add ibc source channel parameter (#63).
- **FEAT**(auth): Implement new exceptions for update password RPC.
- **FEAT**: nft enable RPC and activation params (#39).
- **FEAT**(auth): Add update password feature.
- **FEAT**: enhance balance and market data management in SDK.
- **FEAT**(rpc): implement missing RPCs (#179) (#188).
- **FEAT**(signing): Implement message signing + format.
- **FEAT**(dev): Install `melos`.
- **FEAT**(withdrawals): Implement HD withdrawals.
- **FEAT**: custom token import (#22).
- **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
- **FEAT**: offline private key export (#160).
- **FEAT**(pubkeys): add unbanning support (#161).
- **FEAT**(sdk): Balance manager WIP.
- **FEAT**(fees): integrate fee management (#152).
- **FEAT**(rpc): support max_connected on activation (#149)" (#150).
- **BUG**(tx): Fix broken legacy UTXO tx history.
- **BUG**: fix missing pubkey equality operators.
- **BUG**(tx): Fix and optimise transaction history SDK.
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.

#### `komodo_defi_sdk` - `v0.3.0+1`

- **REFACTOR**: improve code quality and documentation.
- **REFACTOR**(tx history): Fix misrepresented fees field.
- **REFACTOR**(ui): improve balance text widget implementation.
- **REFACTOR**(sdk): improve transaction history and withdrawal managers.
- **REFACTOR**(sdk): update transaction history manager for new architecture.
- **REFACTOR**(sdk): restructure activation and asset management flow.
- **REFACTOR**(sdk): implement dependency injection with GetIt container.
- **REFACTOR**(types): Restructure type packages.
- **PERF**: migrate packages to Dart workspace.
- **PERF**: migrate packages to Dart workspace".
- **FIX**(activation): track activation status to avoid duplicate activation requests (#80)" (#153).
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**(activation): track activation status to avoid duplicate activation requests (#80).
- **FIX**(withdraw): revert temporary IBC channel type changes (#136).
- **FIX**: resolve bug with dispose logic.
- **FIX**: stop KDF when disposed.
- **FIX**(activation): eth PrivateKeyPolicy enum breaking changes (#96).
- **FIX**(trezor,activation): add PrivateKeyPolicy to AuthOptions (#75).
- **FIX**(withdrawal-manager): use legacy RPCs for tendermint withdrawals (#57).
- **FIX**: breaking tendermint config changes and build transformer not using branch-specific content URL for non-master branches (#55).
- **FIX**(native-auth-ops): remove exceptions from logs in KDF restart function (#45).
- **FIX**(withdraw): update amount when isMaxAmount and show dropdown icon (#44).
- **FIX**(transaction-storage): transaction streaming errors and hanging due to storage error (#28).
- **FIX**(multi-sdk): Fix example app withdrawals SDK instance.
- **FIX**(transaction-history): EVM StackOverflow exception (#30).
- **FIX**(example): Fix registration form regression.
- **FIX**(local-exe-ops): local executable startup and registration (#33).
- **FIX**(asset-manager): add missing ticker index initialization (#24).
- **FIX**(example): encrypted seed import (#16).
- **FIX**(assets): Add ticker-safe asset lookup.
- **FIX**(ui): resolve stale asset balance widget.
- **FIX**(native-ops): mobile kdf startup config requires dbdir parameter (#35).
- **FIX**(auth_service): hd wallet registration deadlock (#12).
- **FIX**(market-data-price): try fetch current price from komodo price repository first before cex repository (#167).
- **FIX**(auth_service): legacy wallet bip39 validation (#18).
- **FIX**(transaction-history): non-hd transaction history support (#25).
- **FEAT**(KDF): Make provision for HD mode signing.
- **FEAT**(auth): Add update password feature.
- **FEAT**: enhance balance and market data management in SDK.
- **FEAT**: add configurable seed node system with remote fetching (#85).
- **FEAT**(ui): improve asset list and authentication UI.
- **FEAT**(error-handling): enhance balance and address loading error states.
- **FEAT**(auth): poll trezor connection status and sign out when disconnected (#126).
- **FEAT**(transactions): add activations and withdrawal priority features.
- **FEAT**(ui): update asset components and SDK integrations.
- **FEAT**(market-data): add support for multiple market data providers (#145).
- **FEAT**(pubkey-manager): add pubkey watch function similar to balance watch (#178).
- **FEAT**(withdrawals): Implement HD withdrawals.
- **FEAT**(sdk): redesign balance manager with improved API and reliability.
- **FEAT**: nft enable RPC and activation params (#39).
- **FEAT**(signing): Implement message signing + format.
- **FEAT**(dev): Install `melos`.
- **FEAT**(auth): Implement new exceptions for update password RPC.
- **FEAT**(ui): Address and fee UI enhancements + formatting.
- **FEAT**(withdraw): add ibc source channel parameter (#63).
- **FEAT**(rpc): trading-related RPCs/types (#191).
- **FEAT**(ui): add AssetLogo widget (#78).
- **FEAT**(sdk): add trezor support via RPC and SDK wrappers (#77).
- **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
- **FEAT**(asset): add message signing support flag (#105).
- **FEAT**: custom token import (#22).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**(ui): add helper constructors for AssetLogo from legacy ticker and AssetId (#109).
- **FEAT**(pubkey): add streamed new address API with Trezor confirmations (#123).
- **FEAT**: protect SDK after disposal (#116).
- **FEAT**(asset): Add legacy asset transition helpers.
- **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
- **FEAT**(HD): Implement GUI utility for asset status.
- **FEAT**: offline private key export (#160).
- **FEAT**(activation): disable tx history when using external strategy (#151).
- **FEAT**(pubkeys): add unbanning support.
- **FEAT**(fees): integrate fee management (#152).
- **FEAT**(sdk): Balance manager WIP.
- **BUG**(assets): Fix missing export for legacy extension.
- **BUG**(tx): Fix broken legacy UTXO tx history.
- **BUG**(auth): Fix registration failing on Windows and Windows web builds (#34).
- **BUG**(tx): Fix and optimise transaction history SDK.
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
- **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_defi_types` - `v0.3.0+2`

- **REFACTOR**(tx history): Fix misrepresented fees field.
- **REFACTOR**(types): Restructure type packages.
- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**(debugging): Avoid unnecessary exceptions.
- **FIX**(deps): resolve deps error.
- **FIX**(wasm-ops): fix example app login by improving JS call error handling (#185).
- **FIX**(ui): resolve stale asset balance widget.
- **FIX**(types): export missing RPC types.
- **FIX**(activation): Fix eth activation parsing exception.
- **FIX**(withdraw): revert temporary IBC channel type changes (#136).
- **FIX**: SIA support.
- **FIX**(pubkey-strategy): use new PrivateKeyPolicy constructors for checks (#97).
- **FIX**(activation): eth PrivateKeyPolicy enum breaking changes (#96).
- **FIX**: pub submission errors.
- **FIX**: Add pubkey property needed for GUI.
- **FIX**(trezor,activation): add PrivateKeyPolicy to AuthOptions (#75).
- **FIX**: Fix breaking dependency upgrades.
- **FIX**(fee-info): update tendermint, erc20, and qrc20 `fee_details` response format (#60).
- **FIX**(rpc-password-generator): update password validation to match KDF password policy (#58).
- **FIX**(withdrawal-manager): use legacy RPCs for tendermint withdrawals (#57).
- **FIX**: breaking tendermint config changes and build transformer not using branch-specific content URL for non-master branches (#55).
- **FIX**(native-auth-ops): remove exceptions from logs in KDF restart function (#45).
- **FIX**(types): Fix Sub-class naming.
- **FIX**(bug): Fix JSON list parsing.
- **FIX**(local-exe-ops): local executable startup and registration (#33).
- **FIX**(example): Fix registration form regression.
- **FIX**(transaction-storage): transaction streaming errors and hanging due to storage error (#28).
- **FIX**(types): Make types index private.
- **FIX**(example): encrypted seed import (#16).
- **FEAT**(sdk): add trezor support via RPC and SDK wrappers (#77).
- **FEAT**(auth): Implement new exceptions for update password RPC.
- **FEAT**(signing): Add message signing prefix to models.
- **FEAT**(auth): poll trezor connection status and sign out when disconnected (#126).
- **FEAT**(KDF): Make provision for HD mode signing.
- **FEAT**(market-data): add support for multiple market data providers (#145).
- **FEAT**: enhance balance and market data management in SDK.
- **FEAT**(types): add new models and utility classes for reactive data handling.
- **FEAT**(dev): Install `melos`.
- **FEAT**(sdk): Balance manager WIP.
- **FEAT**(rpc): trading-related RPCs/types (#191).
- **FEAT**(withdrawals): Implement HD withdrawals.
- **FEAT**: add configurable seed node system with remote fetching (#85).
- **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
- **FEAT**(seed): update seed node format (#87).
- **FEAT**: custom token import (#22).
- **FEAT**(pubkey): add streamed new address API with Trezor confirmations (#123).
- **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
- **FEAT**(types): Iterate on withdrawal-related types.
- **FEAT**(withdraw): add ibc source channel parameter (#63).
- **FEAT**(ui): add helper constructors for AssetLogo from legacy ticker and AssetId (#109).
- **FEAT**: offline private key export (#160).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**(asset): add message signing support flag (#105).
- **FEAT**(HD): Implement GUI utility for asset status.
- **FEAT**(auth): allow weak password in auth options (#54).
- **FEAT**(fees): integrate fee management (#152).
- **BUG**(import): Fix incorrect encrypted seed parsing.
- **BUG**: fix missing pubkey equality operators.
- **BUG**(auth): Fix registration failing on Windows and Windows web builds (#34).
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).

#### `komodo_symbol_converter` - `v0.3.0+1`

- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FEAT**: offline private key export (#160).
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.

#### `komodo_ui` - `v0.3.0+1`

- **REFACTOR**: improve code quality and documentation.
- **PERF**: migrate packages to Dart workspace.
- **PERF**: migrate packages to Dart workspace".
- **FIX**(ui): make Divided button min width.
- **FIX**: Fix breaking dependency upgrades.
- **FIX**(fee-info): update tendermint, erc20, and qrc20 `fee_details` response format (#60).
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**(ui): convert error display to stateful widget to toggle detailed error message (#46).
- **FIX**(withdraw): update amount when isMaxAmount and show dropdown icon (#44).
- **FEAT**(ui): Address and fee UI enhancements + formatting.
- **FEAT**(ui): allow customizing SourceAddressField header (#135).
- **FEAT**: offline private key export (#160).
- **FEAT**(ui): add helper constructors for AssetLogo from legacy ticker and AssetId (#109).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**(KDF): Make provision for HD mode signing.
- **FEAT**(source-address-field): add show balance toggle (#43).
- **FEAT**: enhance balance and market data management in SDK.
- **FEAT**(ui): add AssetLogo widget (#78).
- **FEAT**(transactions): add activations and withdrawal priority features.
- **FEAT**(ui): update asset components and SDK integrations.
- **FEAT**(ui): enhance withdrawal form components with better validation and feedback.
- **FEAT**(ui): add hero support for coin icons (#159).
- **FEAT**(signing): Implement message signing + format.
- **FEAT**(dev): Install `melos`.
- **FEAT**(sdk): Balance manager WIP.
- **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
- **FEAT**: custom token import (#22).
- **FEAT**(ui): Migrate withdrawal-related widgets from KW.
- **FEAT**(sdk): Implement remaining SDK withdrawal functionality.
- **FEAT**(UI): Migrate QR code scanner from KW.
- **FEAT**(ui): redesign core input components with improved UX.
- **DOCS**(ui): Document UI package structure.
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.

#### `komodo_wallet_build_transformer` - `v0.3.0+1`

- **REFACTOR**(build_transformer): move api release download and extraction to separate files (#23).
- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**: breaking tendermint config changes and build transformer not using branch-specific content URL for non-master branches (#55).
- **FIX**(build-transformer): ios xcode errors (#6).
- **FIX**(build_transformer): npm error when building without `package.json` (#3).
- **FEAT**: offline private key export (#160).
- **FEAT**(wallet_build_transformer): add flexible CDN support (#144).
- **FEAT**(ui): adjust error display layout for narrow screens (#114).
- **FEAT**: enhance balance and market data management in SDK.
- **FEAT**(dev): Install `melos`.
- **FEAT**(hd): HD withdrawal supporting widgets and (WIP) multi-instance example.
- **FEAT**(build): Add regex support for KDF download.
- **FEAT**(builds): Add regex pattern support for KDF download.
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.
- **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_wallet_cli` - `v0.3.0+1`

- **PERF**: migrate packages to Dart workspace".
- **PERF**: migrate packages to Dart workspace.
- **FIX**(pub): add non-generic description.
- **FIX**: unify+upgrade Dart/Flutter versions.
- **FIX**(cli): Fix encoding for KDF config updater script.
- **FEAT**: offline private key export (#160).
- **FEAT**(dev): Install `melos`.
- **BUG**(auth): Fix registration failing on Windows and Windows web builds (#34).
- **BREAKING** **FEAT**: add Flutter Web WASM support with OPFS interop extensions (#176).
- **BREAKING** **FEAT**(sdk): Multi-SDK instance support.
- **BREAKING** **CHORE**: unify Dart SDK (^3.9.0) and Flutter (>=3.35.0 <3.36.0) constraints across workspace.

#### `komodo_cex_market_data` - `v0.0.2+1`

- **FEAT**(market-data): add support for multiple market data providers (#145).
- **FEAT**: offline private key export (#160).
- **FEAT**: migrate komodo_cex_market_data from komod-wallet (#37).
