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

## Preview inputs

This RC uses the combined Solana and Bitcoin/TRON LI.FI preview KDF
`fd8249c904ae1c75d66fce1c1e361686f13d723c` on `charl-temp/solana-combined`,
with bundled coins `b4e3fbfb0d3071a3045ef6bd7d45af6569d5955e`. The catalog
contains wallet-only SOL and USDC-SOL, plus the testnet assets TESTSOL,
TESTUSDC-TESTSOL and MARTY for manual Devnet swaps. All seven KDF allowlists
remain tied to the preview engine until the official engine is available.
[SDK #463](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/463) · [Coins #2103](https://github.com/GLEECBTC/coins/pull/2103)
[SDK #457](https://github.com/GLEECBTC/komodo-defi-sdk-flutter/pull/457) · [KDF #49](https://github.com/GLEECBTC/kdf-internal/pull/49)

The initial Wallet 0.11.0 RC uses historical SDK `9eddb263` with the same KDF
and coins pins. Its final app pin follows the accepted SDK main commit and
release tag. See the [release checklist](RELEASE_0.10.0_CHECKLIST.md).
