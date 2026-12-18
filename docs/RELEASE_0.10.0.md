# Komodo DeFi Flutter SDK 0.10.0 release candidate

The SDK adds Solana wallet support, session-bound wallet authorization and
native Electrum performance improvements for Gleec Wallet 0.11.0. Use a single
versioned checkout for the SDK and its companion packages. The release tag
will identify the full workspace once the official KDF input is qualified.

## Upgrade and migration

- Use Flutter `3.50.0` and Dart `3.14.0`. Resolve the full workspace with
  `dart pub get --enforce-lockfile`, keeping companion package constraints in sync.
- Custom `IAuthService` implementations and test doubles must add
  `verifyPassword` and `retryWalletDeletionCleanup`. They must also accept
  `provisioningId` on `register`, `expectedWalletId` and `expectedSession` on
  `updatePassword`, and `allowActiveWallet` on `deleteWallet`. Capture the
  intended wallet and session before awaiting a sensitive operation. A
  `WalletDeletionCommittedException` means the engine has already removed
  the wallet and the caller can retry catalog cleanup only.
  [SDK #448](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/448) · [SDK #450](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/450)
- The SDK uses its resolved asset catalog when starting KDF. Review any
  custom startup code that assumes the engine always boots with the bundled
  catalog. The caller's runtime update and isolation policy still applies.
  [SDK #455](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/455)
- Solana introduces typed protocol and RPC cases. Update exhaustive switches
  that consume those types. Production wallet use covers SOL and classic SPL
  assets, subject to the catalog and engine. Testnet trading requires its own
  configured preview. Mainnet trading, SPL Max and Token-2022 remain gated.
  Versioned transaction history and late-token backfill have separate engine
  acceptance tests. [SDK #454](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/454) · [KDF #35](https://github.com/GLEECBTC/kdf-internal/pull/35)
- Apps that build for iOS or macOS with Swift Package Manager must run
  `dart run komodo_defi_framework:prepare_apple_kdf ios` (or `macos`) after
  `flutter pub get` and again whenever the KDF pin changes. It verifies the
  pinned archive and packages KDF as a local XCFramework. The iOS package
  links KDF into its own dynamic framework, so archived apps keep its exports
  without export or strip settings. CocoaPods builds keep using the podspecs.
  See the [framework README](../packages/komodo_defi_framework/README.md#apple-builds-with-swift-package-manager).
  [SDK #468](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/468) · [SDK #482](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/482)
- `CoinGeckoRepository` now takes current prices and 24h changes from
  `fetchCoinPrices`, batched across lookups. Custom `ICoinGeckoProvider`
  implementations must return each coin's `lastUpdatedTimestamp` and
  `change24h` there. A price without an update time, or one updated more than
  an hour ago, is refused.
  [SDK #491](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/491)

## Other changes

- Native KDF can use supported Electrum secure WebSocket servers through a
  local bridge, with SSL fallback. The process also raises its file descriptor
  soft limit within the operating system limit. [SDK #459](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/459) · [SDK #460](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/460)
- Desktop data-directory migration verifies copied files before switching.
  Encrypted wallet data in the iOS KDF directory is excluded from device
  backups. [SDK #456](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/456) · [SDK #458](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/458)
- Activation attempts back off after repeated matching failures. Historical
  price queries reuse cached dates and can fall back to another provider.
  [SDK #443](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/443) · [SDK #461](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/461)
- The new `komodo_device_vault` plugin keeps secrets behind the device
  owner's check on iOS, macOS and Android; no SDK package depends on it. Its
  storage names and security settings come from the app's native
  configuration: the Info.plist keys `DeviceVaultKeychainService`,
  `DeviceVaultKeychainGroup`, `DeviceVaultInstallMarker`,
  `DeviceVaultVerifyOwnerOnRead`, `DeviceVaultPasswordDomain` and
  `DeviceVaultPasswordManagerSave`, and the Android `<meta-data>` names
  `com.komodo.devicevault.PREFERENCES`, `com.komodo.devicevault.KEY_PREFIX`,
  `com.komodo.devicevault.REQUIRE_INSTALL_MARKER` and
  `com.komodo.devicevault.INSTALL_MARKER`. Changing a storage name hides the
  records stored under the old one. Android needs a `FlutterFragmentActivity`,
  and macOS a signed app with a Keychain access group entitlement. See the
  [plugin README](../packages/komodo_device_vault/README.md).
  [SDK #485](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/485)
- Windows builds with `--dart-define=GLEEC_WINDOWS_EXECUTABLE_KDF=true` run
  `kdf.exe` from the app executable's directory instead of loading the KDF
  library. The startup configuration, credentials included, passes only
  through a per-launch named pipe for the current user, and a job object ends
  the process with the app.
  [SDK #472](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/472)
- `KomodoDefiSdkConfig.refreshSeedNodesInBackground`, off by default, lets an
  engine the SDK starts itself use the last fetched or bundled seed-node list
  instead of waiting up to 15 seconds for the remote list, which refreshes in
  the background for the next start.
  [SDK #489](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/489)
- A `register` retry that reaches a wallet KDF already saved checks the
  supplied recovery phrase and wallet type before resuming it, and throws
  `AuthException` on a mismatch.
  [SDK #467](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/467)
- Current-price lookups reach every price repository, and Binance quotes
  current prices and 24h changes only from pairs that trade.
  [SDK #490](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/490)

## Package versions

| Package | Previous | Candidate |
| --- | --- | --- |
| `komodo_defi_sdk` | `0.9.0` | `0.10.0` |
| `komodo_defi_framework` | `0.7.0` | `0.8.0` |
| `komodo_defi_local_auth` | `0.7.0` | `0.8.0` |
| `komodo_defi_rpc_methods` | `0.8.0` | `0.9.0` |
| `komodo_defi_types` | `0.7.0` | `0.8.0` |
| `komodo_coins` | `0.5.0` | `0.6.0` |
| `komodo_coin_updates` | `2.2.0` | `2.3.0` |
| `komodo_cex_market_data` | `0.2.0` | `0.3.0` |
| `komodo_wallet_build_transformer` | `0.5.1` | `0.5.2` |
| `komodo_defi_harness` | `0.2.0` | `0.3.0` |
| `komodo_ui` | `0.3.4` | `0.3.5` |
| `komodo_legacy_wallet_migration` | `0.1.2` | `0.1.3` |
| `komodo_wallet_cli` | `0.6.1` | `0.6.2` |
| `komodo_device_vault` | — | `0.1.0` |

## Engine and catalog inputs

This RC pins KDF `v3.3.0-beta`, commit
`bbe81f87c09a0ca273c5c2950d0df1e05d781599` on KDF's `main` branch, for all
seven targets. Its source includes the Solana and Bitcoin/TRON LI.FI engine
changes. Builds fetch the archives from `devbuilds.gleec.com`, with a mirror
as fallback, and the framework's build manifest pins one archive checksum per
target.
[SDK #480](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/480) · [KDF #35](https://github.com/GLEECBTC/kdf-internal/pull/35) · [KDF #49](https://github.com/GLEECBTC/kdf-internal/pull/49)

The bundled coins are frozen at `43c696e9bb2626ebdd24c5b0a4e7e14c5dd9c4a7`,
with build-time updates disabled and runtime updates enabled. The catalog
still contains wallet-only SOL and USDC-SOL, plus the testnet assets TESTSOL,
TESTUSDC-TESTSOL and MARTY for manual Devnet swaps.
[Coins #2103](https://github.com/GLEECBTC/coins/pull/2103)

The Wallet 0.11.0 candidate pins this SDK release branch. Its final app pin
follows the accepted SDK main commit and release tag. See the
[release checklist](RELEASE_0.10.0_CHECKLIST.md).
