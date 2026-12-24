// sdk_config.dart
import 'package:komodo_coin_updates/komodo_coin_updates.dart';
import 'package:komodo_cex_market_data/komodo_cex_market_data.dart';
import 'package:komodo_defi_sdk/src/activation/activation_policy.dart';
import 'package:komodo_defi_sdk/src/transaction_history/transaction_history_cache_policy.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

/// Application-owned amendment of one normalized asset configuration.
///
/// The callback runs before the SDK parses the configuration into an [Asset].
/// It must return a new map and should preserve fields it does not own.
typedef AssetConfigTransform = JsonMap Function(JsonMap config);

class KomodoDefiSdkConfig {
  const KomodoDefiSdkConfig({
    this.defaultAssets = const {'KMD', 'BTC', 'ETH', 'DOC', 'MARTY'},
    this.preActivateDefaultAssets = true,
    this.preActivateHistoricalAssets = true,
    this.preActivateCustomTokenAssets = true,
    this.persistTransactionHistory = true,
    this.transactionHistoryCachePolicy = const TransactionHistoryCachePolicy(),
    this.maxPreActivationAttempts = 3,
    this.activationRetryDelay = const Duration(seconds: 2),
    this.activatedAssetsCacheTtl = const Duration(seconds: 10),
    this.activatedAssetsCacheFetchTimeout = const Duration(seconds: 30),
    this.marketDataConfig = const MarketDataConfig(),
    this.tronProApiKey,
    this.tronGaslessProvider,
    this.solanaCapabilities = const SolanaCapabilities(),
    this.assetConfigTransform,
    this.assetsAutoUpdate = true,
    this.assetsStorageNamespace,
    this.assetsRuntimeUpdateConfig,
    this.assetsDataFactory,
    this.initialActivationPolicy,
    this.lifiProxyUrl,
    this.lifiIntegrator,
    this.desktopDataDirectory,
    this.refreshSeedNodesInBackground = false,
  });

  /// Set of asset IDs that should be enabled by default
  final Set<String> defaultAssets;

  /// Whether to automatically activate default assets on login
  final bool preActivateDefaultAssets;

  /// Whether to automatically activate previously used assets on login
  final bool preActivateHistoricalAssets;

  /// Whether to automatically activate custom tokens on login
  final bool preActivateCustomTokenAssets;

  /// Whether transaction history is cached on disk between sessions.
  ///
  /// When enabled, a coin details page renders its known history immediately on
  /// a cold start instead of waiting for the first network round trip. The
  /// cache is derived state and is always refreshed from the network, so
  /// disabling this costs latency rather than correctness.
  ///
  /// The SDK encrypts persisted history using a random platform-protected key.
  /// Cached history survives sign-out; wallet deletion attempts to purge rows.
  /// Physical storage failures may retain encrypted rows after deletion.
  /// If secure storage is unavailable, the SDK uses bounded memory instead.
  final bool persistTransactionHistory;

  /// Limits applied to history persistence and the in-memory fallback alike.
  final TransactionHistoryCachePolicy transactionHistoryCachePolicy;

  /// Maximum number of retry attempts for pre-activation
  final int maxPreActivationAttempts;

  /// Delay between retry attempts
  final Duration activationRetryDelay;

  /// Time-to-live for the activated assets cache.
  /// Set to [Duration.zero] to disable caching.
  final Duration activatedAssetsCacheTtl;

  /// Liveness ceiling on a single activated-assets read.
  ///
  /// Not a latency budget: it exists so `get_enabled_coins` can never fail to
  /// return, which would otherwise defeat every deadline built on top of it.
  final Duration activatedAssetsCacheFetchTimeout;

  /// Configuration for market data repositories
  final MarketDataConfig marketDataConfig;

  /// No longer used. Transaction history now uses TRONGrid which requires no
  /// API key. Retained for backward compatibility.
  final String? tronProApiKey;

  /// Optional Tron GasFree provider config. When set, TRX platform activations
  /// enable gas-free (gasless) TRC20 transfers where the fee is paid in the
  /// token. Held in memory only — never persisted.
  final TronGaslessProviderConfig? tronGaslessProvider;

  /// Capabilities verified for the exact Solana engine bundled by the host.
  /// Disabled by default: recognizing a protocol does not establish support in
  /// an older engine or readiness of experimental withdrawal/trading paths.
  final SolanaCapabilities solanaCapabilities;

  /// Optional application policy applied to each normalized asset config
  /// before it enters the SDK asset registry.
  ///
  /// Product allowlists belong here rather than in generic SDK capability
  /// logic. SDK bootstrap applies the transform to bundled, remote, and cached
  /// registry views without persisting its result.
  final AssetConfigTransform? assetConfigTransform;

  /// Whether catalog background updates are enabled. Candidate snapshots must
  /// explicitly disable this, independently of runtime config metadata.
  final bool assetsAutoUpdate;

  /// Isolates cached catalogs and custom tokens from production storage.
  final String? assetsStorageNamespace;

  /// Explicit catalog source configuration for immutable candidate snapshots.
  final AssetRuntimeUpdateConfig? assetsRuntimeUpdateConfig;

  /// Injectable catalog sources, including isolated local fixture catalogs.
  final CoinConfigDataFactory? assetsDataFactory;

  /// Policy installed before SDK services can react to a restored session.
  ///
  /// Hosts that require a remote policy should supply a loading snapshot, then
  /// publish the lookup result through the SDK's activation policy service.
  /// Null keeps standalone SDK clients unrestricted by default.
  final ActivationPolicySnapshot? initialActivationPolicy;

  /// Komodo proxy URL for routed swaps' LI.FI requests, handed to KDF at
  /// startup as `lifi_proxy_url`. Null leaves KDF on LI.FI's public API, which
  /// rate-limits each network address. See `KdfStartupConfig.lifiProxyUrl`.
  final String? lifiProxyUrl;

  /// Optional deployment commission policy; null requests no commission.
  final LifiIntegratorConfig? lifiIntegrator;

  /// Where KDF keeps its data on Windows and Linux. Null keeps it in
  /// `Documents/.kdf`, which Windows often backs up to OneDrive.
  final KdfDesktopDataDirectory? desktopDataDirectory;

  /// Whether an engine this SDK starts itself takes the bundled seed-node
  /// list, or the last one fetched, instead of waiting for the remote list.
  ///
  /// Off by default: every start waits for the remote list, for up to its
  /// timeout, and falls back to the bundled list. When on, the remote list
  /// refreshes in the background, one request at a time, for the next start;
  /// a start waits for it only when the bundled list is missing or broken.
  /// Starts are faster, but a start can use an older peer list than the
  /// remote one until the next start.
  ///
  /// Applies only to an engine the SDK starts: no host config, or a local
  /// one. A remote engine keeps its own peers.
  final bool refreshSeedNodesInBackground;

  KomodoDefiSdkConfig copyWith({
    Set<String>? defaultAssets,
    bool? preActivateDefaultAssets,
    bool? preActivateHistoricalAssets,
    bool? preActivateCustomTokenAssets,
    bool? persistTransactionHistory,
    TransactionHistoryCachePolicy? transactionHistoryCachePolicy,
    int? maxPreActivationAttempts,
    Duration? activationRetryDelay,
    Duration? activatedAssetsCacheTtl,
    Duration? activatedAssetsCacheFetchTimeout,
    MarketDataConfig? marketDataConfig,
    String? tronProApiKey,
    TronGaslessProviderConfig? tronGaslessProvider,
    SolanaCapabilities? solanaCapabilities,
    AssetConfigTransform? assetConfigTransform,
    bool? assetsAutoUpdate,
    String? assetsStorageNamespace,
    AssetRuntimeUpdateConfig? assetsRuntimeUpdateConfig,
    CoinConfigDataFactory? assetsDataFactory,
    ActivationPolicySnapshot? initialActivationPolicy,
    String? lifiProxyUrl,
    LifiIntegratorConfig? lifiIntegrator,
    bool clearLifiIntegrator = false,
    KdfDesktopDataDirectory? desktopDataDirectory,
    bool? refreshSeedNodesInBackground,
  }) {
    return KomodoDefiSdkConfig(
      defaultAssets: defaultAssets ?? this.defaultAssets,
      preActivateDefaultAssets:
          preActivateDefaultAssets ?? this.preActivateDefaultAssets,
      preActivateHistoricalAssets:
          preActivateHistoricalAssets ?? this.preActivateHistoricalAssets,
      preActivateCustomTokenAssets:
          preActivateCustomTokenAssets ?? this.preActivateCustomTokenAssets,
      persistTransactionHistory:
          persistTransactionHistory ?? this.persistTransactionHistory,
      transactionHistoryCachePolicy:
          transactionHistoryCachePolicy ?? this.transactionHistoryCachePolicy,
      maxPreActivationAttempts:
          maxPreActivationAttempts ?? this.maxPreActivationAttempts,
      activationRetryDelay: activationRetryDelay ?? this.activationRetryDelay,
      activatedAssetsCacheTtl:
          activatedAssetsCacheTtl ?? this.activatedAssetsCacheTtl,
      activatedAssetsCacheFetchTimeout:
          activatedAssetsCacheFetchTimeout ??
          this.activatedAssetsCacheFetchTimeout,
      marketDataConfig: marketDataConfig ?? this.marketDataConfig,
      tronProApiKey: tronProApiKey ?? this.tronProApiKey,
      tronGaslessProvider: tronGaslessProvider ?? this.tronGaslessProvider,
      solanaCapabilities: solanaCapabilities ?? this.solanaCapabilities,
      assetConfigTransform: assetConfigTransform ?? this.assetConfigTransform,
      assetsAutoUpdate: assetsAutoUpdate ?? this.assetsAutoUpdate,
      assetsStorageNamespace:
          assetsStorageNamespace ?? this.assetsStorageNamespace,
      assetsRuntimeUpdateConfig:
          assetsRuntimeUpdateConfig ?? this.assetsRuntimeUpdateConfig,
      assetsDataFactory: assetsDataFactory ?? this.assetsDataFactory,
      initialActivationPolicy:
          initialActivationPolicy ?? this.initialActivationPolicy,
      lifiProxyUrl: lifiProxyUrl ?? this.lifiProxyUrl,
      lifiIntegrator: clearLifiIntegrator
          ? null
          : lifiIntegrator ?? this.lifiIntegrator,
      desktopDataDirectory: desktopDataDirectory ?? this.desktopDataDirectory,
      refreshSeedNodesInBackground:
          refreshSeedNodesInBackground ?? this.refreshSeedNodesInBackground,
    );
  }
}
