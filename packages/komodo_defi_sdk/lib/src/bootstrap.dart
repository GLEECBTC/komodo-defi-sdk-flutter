// ignore_for_file: cascade_invocations

import 'dart:developer';

import 'package:get_it/get_it.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:komodo_cex_market_data/komodo_cex_market_data.dart';
import 'package:komodo_coin_updates/komodo_coin_updates.dart';
import 'package:komodo_coins/komodo_coins.dart';
import 'package:komodo_defi_framework/komodo_defi_framework.dart';
import 'package:komodo_defi_local_auth/komodo_defi_local_auth.dart';
import 'package:komodo_defi_sdk/komodo_defi_sdk.dart';
import 'package:komodo_defi_sdk/src/_internal_exports.dart';
import 'package:komodo_defi_sdk/src/storage/wallet_storage_namespace.dart';
import 'package:komodo_defi_sdk/src/activation_config/hive_adapters.dart';
import 'package:komodo_defi_sdk/src/fees/fee_manager.dart';
import 'package:komodo_defi_sdk/src/gasless/gasless_capability_registry.dart';
import 'package:komodo_defi_sdk/src/market_data/market_data_manager.dart'
    show CexMarketDataManager, MarketDataManager;
import 'package:komodo_defi_sdk/src/message_signing/message_signing_manager.dart';
import 'package:komodo_defi_sdk/src/pubkeys/pubkey_manager.dart';
import 'package:komodo_defi_sdk/src/sdk/solana_catalog_policy.dart';
import 'package:komodo_defi_sdk/src/storage/secure_rpc_password_mixin.dart';
import 'package:komodo_defi_sdk/src/streaming/event_streaming_manager.dart';
import 'package:komodo_defi_sdk/src/withdrawals/legacy_withdrawal_manager.dart';
import 'package:komodo_defi_sdk/src/withdrawals/pending_gasless_transfer_repository.dart';
import 'package:komodo_defi_sdk/src/withdrawals/solana_withdrawal_journal.dart';
import 'package:komodo_defi_sdk/src/withdrawals/withdrawal_manager.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:meta/meta.dart' show visibleForTesting;

var _activationConfigHiveInitialized = false;

/// Clears every wallet-scoped cache when a wallet is deleted.
///
/// `deleteWallet` removes the wallet from KDF and from secure storage, and
/// nothing else - so derived addresses, activation preferences, the enabled
/// asset list and transaction history all used to outlive the wallet they
/// described. Explicit deletion purges these caches while retaining encrypted
/// transfer recovery records outside the cache lifecycle.
///
/// Every purge is best-effort and independent: a cache that will not clear
/// must not make a deleted wallet look undeleted, and must not stop the other
/// caches from clearing.
///
/// Registered as an awaited [KomodoDefiAuth.onWalletDeletion] hook rather
/// than a [KomodoDefiAuth.walletDeletions] listener: `deleteWallet` must not
/// return while these purges are still running, or a caller that promptly
/// recreates the same wallet has its freshly persisted caches swept away by
/// the tail of the previous deletion.
Future<void> _wireWalletDeletionPurge(GetIt container) async {
  // Registered only when the SDK persists transaction history. Resolved from
  // this container rather than a shared variable so concurrently
  // bootstrapping SDK instances cannot hand each other their stores.
  final transactionStorage = container.isRegistered<HiveTransactionStorage>()
      ? container<HiveTransactionStorage>()
      : null;
  final auth = await container.getAsync<KomodoDefiLocalAuth>();
  final assetHistory = container<AssetHistoryStorage>();
  final pubkeys = await container.getAsync<PubkeyManager>();
  final activationConfig = await container.getAsync<ActivationConfigService>();

  auth.onWalletDeletion((walletId) async {
    for (final purge in <(String, Future<void> Function())>[
      (
        'transaction history',
        () async => transactionStorage?.purgeWallet(walletId),
      ),
      ('pubkeys', () => pubkeys.purgeWallet(walletId)),
      ('activation config', () => activationConfig.repo.purgeWallet(walletId)),
      ('asset history', () => assetHistory.clearWalletAssets(walletId)),
    ]) {
      try {
        await purge.$2();
      } on Object catch (error) {
        log(
          'Failed to purge ${purge.$1} for a deleted wallet: '
          '${DiagnosticSanitizer.safeError(error)}',
          name: 'Bootstrap',
        );
      }
    }
  });
}

final class _SdkAssetConfigTransform implements CoinConfigTransform {
  const _SdkAssetConfigTransform(this._transform);

  final AssetConfigTransform _transform;

  @override
  bool needsTransform(JsonMap config) => true;

  @override
  JsonMap transform(JsonMap config) => _transform(JsonMap.unmodifiable(config));
}

final class _ExplicitAssetRuntimeConfigRepository
    extends AssetRuntimeUpdateConfigRepository {
  _ExplicitAssetRuntimeConfigRepository(this.config);
  final AssetRuntimeUpdateConfig config;

  @override
  Future<AssetRuntimeUpdateConfig> load() async => config;
}

Future<void> _ensureActivationConfigHiveInitialized() async {
  if (_activationConfigHiveInitialized) return;
  await Hive.initFlutter();
  await HiveTransactionStorage.retireLegacyCache();
  registerActivationConfigAdapters();
  _activationConfigHiveInitialized = true;
}

/// Where each engine start that auth makes gets its seed nodes.
///
/// [KomodoDefiSdkConfig.refreshSeedNodesInBackground] applies only to an
/// engine the SDK starts itself, on a [LocalConfig]. Each call makes a new
/// [StartupSeedNodes], so SDK instances never share peer state.
@visibleForTesting
SeedNodeLoader seedNodeLoaderFor(
  KomodoDefiSdkConfig config,
  IKdfHostConfig hostConfig,
) => config.refreshSeedNodesInBackground && hostConfig is LocalConfig
    ? StartupSeedNodes().load
    : SeedNodeService.fetchSeedNodes;

/// Bootstrap the SDK's dependencies
Future<void> bootstrap({
  required IKdfHostConfig? hostConfig,
  required KomodoDefiSdkConfig config,
  required GetIt container,
  KomodoDefiFramework? kdfFramework,
  void Function(String)? externalLogger,
}) async {
  log('Bootstrap: Starting dependency injection setup...', name: 'Bootstrap');
  final stopwatch = Stopwatch()..start();

  config.tronGaslessProvider?.validate();

  // Restored-session callbacks can request activation during initialization.
  // Install host policy before registering any asynchronous SDK dependency.
  container.registerSingleton<ActivationPolicy>(
    ActivationPolicy(initial: config.initialActivationPolicy),
  );

  container.registerSingleton(
    GaslessCapabilityRegistry(
      pinnedProviderAddress: config.tronGaslessProvider?.serviceProvider,
    ),
  );
  container.registerSingleton<GaslessTransferKeyValueStorage>(
    SecureGaslessTransferStorage(),
  );
  container.registerSingleton<PendingGaslessTransferRepository>(
    SecurePendingGaslessTransferRepository(
      storage: container<GaslessTransferKeyValueStorage>(),
    ),
  );
  container.registerSingleton<SolanaWithdrawalJournal>(
    SecureSolanaWithdrawalJournal(
      storage: container<GaslessTransferKeyValueStorage>(),
    ),
  );

  final rpcPassword = await SecureRpcPasswordMixin().ensureRpcPassword();

  // Framework and core dependencies
  container.registerSingletonAsync<KomodoDefiFramework>(() async {
    if (kdfFramework != null) return kdfFramework;

    final resolvedHostConfig =
        hostConfig ?? LocalConfig(https: false, rpcPassword: rpcPassword);

    return KomodoDefiFramework.create(
      hostConfig: resolvedHostConfig,
      externalLogger: externalLogger,
    );
  });

  container.registerSingletonAsync<ApiClient>(() async {
    final framework = await container.getAsync<KomodoDefiFramework>();
    return framework.client;
  }, dependsOn: [KomodoDefiFramework]);

  // Event streaming manager (internal use by managers for real-time updates)
  container.registerSingletonAsync<EventStreamingManager>(() async {
    final framework = await container.getAsync<KomodoDefiFramework>();
    return EventStreamingManager(
      client: framework.client,
      eventService: framework.streaming,
    );
  }, dependsOn: [KomodoDefiFramework]);

  // Auth and storage dependencies
  container.registerSingletonAsync<KomodoDefiLocalAuth>(() async {
    final framework = await container.getAsync<KomodoDefiFramework>();
    final authHostConfig =
        hostConfig ?? LocalConfig(https: false, rpcPassword: rpcPassword);
    final auth = KomodoDefiLocalAuth(
      kdf: framework,
      hostConfig: authHostConfig,
      loadSeedNodes: seedNodeLoaderFor(config, authHostConfig),
      lifiProxyUrl: config.lifiProxyUrl,
      lifiIntegrator: config.lifiIntegrator,
      desktopDataDirectory: config.desktopDataDirectory,
      // The sources the asset manager below reads, so KDF lists every asset
      // the SDK offers. All null is the bundled catalog, as before.
      startupCatalog: KdfStartupCatalog(
        dataFactory: config.assetsDataFactory,
        storageNamespace: config.assetsStorageNamespace,
        runtimeUpdateConfig: config.assetsRuntimeUpdateConfig,
      ),
    );
    await auth.ensureInitialized();
    return auth;
  }, dependsOn: [KomodoDefiFramework]);

  container.registerSingletonAsync<WalletAssetSelection>(
    () async =>
        WalletAssetSelection(await container.getAsync<KomodoDefiLocalAuth>()),
    dependsOn: [KomodoDefiLocalAuth],
  );

  // Asset history storage singletons
  container.registerLazySingleton(AssetHistoryStorage.new);
  final assetConfigTransform = config.assetConfigTransform;
  final coinConfigTransformer = CoinConfigTransformer(
    additionalTransforms: [
      if (assetConfigTransform != null)
        _SdkAssetConfigTransform(assetConfigTransform),
      SolanaCatalogPolicy(config.solanaCapabilities),
    ],
  );
  container.registerSingletonAsync<KomodoAssetsUpdateManager>(
    () async => KomodoAssetsUpdateManager(
      transformer: coinConfigTransformer,
      enableAutoUpdate: config.assetsAutoUpdate,
      appName: config.assetsStorageNamespace,
      storageNamespace: config.assetsStorageNamespace,
      configRepository: config.assetsRuntimeUpdateConfig == null
          ? null
          : _ExplicitAssetRuntimeConfigRepository(
              config.assetsRuntimeUpdateConfig!,
            ),
      dataFactory: config.assetsDataFactory,
      // Application policy is a transient registry view. Persist only the
      // normalized upstream config so changing provider/build policy cannot
      // leave stale token enrollment in Hive.
      persistenceTransformer: const CoinConfigTransformer(),
    ),
  );

  // Activation configuration service (must be available before ActivationManager)
  container.registerSingletonAsync<ActivationConfigService>(() async {
    await _ensureActivationConfigHiveInitialized();
    final auth = await container.getAsync<KomodoDefiLocalAuth>();
    final repo = HiveActivationConfigRepository();
    return ActivationConfigService(
      repo,
      walletIdResolver: () async => (await auth.currentUser)?.walletId,
      authStateChanges: auth.authStateChanges,
    );
  }, dependsOn: [KomodoDefiLocalAuth]);

  // Register asset manager first since it's a core dependency
  container.registerSingletonAsync<AssetManager>(() async {
    final auth = await container.getAsync<KomodoDefiLocalAuth>();
    final assetManager = AssetManager(
      auth,
      config,
      () => container<ActivationManager>(),
      container<KomodoAssetsUpdateManager>(),
      () => container<ActivatedAssetsCache>(),
    );
    await assetManager.init();
    // Will be removed in near future after KW is fully migrated to KDF
    await assetManager.initTickerIndex();
    return assetManager;
  }, dependsOn: [KomodoDefiLocalAuth]);

  container.registerSingletonAsync<ActivatedAssetsCache>(() async {
    final client = await container.getAsync<ApiClient>();
    final auth = await container.getAsync<KomodoDefiLocalAuth>();
    final assets = await container.getAsync<AssetManager>();
    return ActivatedAssetsCache(
      client: client,
      auth: auth,
      assetLookup: assets,
      ttl: config.activatedAssetsCacheTtl,
      fetchTimeout: config.activatedAssetsCacheFetchTimeout,
    );
  }, dependsOn: [ApiClient, KomodoDefiLocalAuth, AssetManager]);

  // Register BalanceManager BEFORE ActivationManager to avoid circular dependency
  container.registerSingletonAsync<BalanceManager>(() async {
    final assets = await container.getAsync<AssetManager>();
    final auth = await container.getAsync<KomodoDefiLocalAuth>();
    final eventStreamingManager = await container
        .getAsync<EventStreamingManager>();

    // Create BalanceManager without its dependencies on SharedActivationCoordinator and PubkeyManager initially
    return BalanceManager(
      activationCoordinator:
          null, // Will be set after SharedActivationCoordinator is created
      assetLookup: assets,
      pubkeyManager: null, // Will be set after PubkeyManager is created
      auth: auth,
      eventStreamingManager: eventStreamingManager,
      assetHistoryStorage: container<AssetHistoryStorage>(),
    );
  }, dependsOn: [AssetManager, KomodoDefiLocalAuth, EventStreamingManager]);

  // Register activation manager with asset manager dependency
  container.registerSingletonAsync<ActivationManager>(
    () async {
      final client = await container.getAsync<ApiClient>();
      final auth = await container.getAsync<KomodoDefiLocalAuth>();
      final assetManager = await container.getAsync<AssetManager>();
      final balanceManager = await container.getAsync<BalanceManager>();
      final configService = await container.getAsync<ActivationConfigService>();
      final activatedAssetsCache = await container
          .getAsync<ActivatedAssetsCache>();

      final activationManager = ActivationManager(
        client,
        auth,
        container<AssetHistoryStorage>(),
        assetManager,
        balanceManager,
        configService,
        // Needed here to add custom tokens to the same instance
        // as the asset manager
        container<KomodoAssetsUpdateManager>(),
        activatedAssetsCache,
        tronGaslessProvider: config.tronGaslessProvider,
        solanaCapabilities: config.solanaCapabilities,
        gaslessCapabilities: container<GaslessCapabilityRegistry>(),
        activationPolicy: container<ActivationPolicy>(),
      );

      return activationManager;
    },
    dependsOn: [
      ApiClient,
      KomodoDefiLocalAuth,
      AssetManager,
      BalanceManager,
      ActivationConfigService,
      KomodoAssetsUpdateManager,
      ActivatedAssetsCache,
    ],
  );

  container.registerSingletonAsync<NftActivationService>(
    () async {
      final client = await container.getAsync<ApiClient>();
      final assetManager = await container.getAsync<AssetManager>();
      final activatedAssetsCache = await container
          .getAsync<ActivatedAssetsCache>();
      return NftActivationService(
        client,
        assetManager,
        activatedAssetsCache,
        activationPolicy: container<ActivationPolicy>(),
        auth: await container.getAsync<KomodoDefiLocalAuth>(),
        activationManager: await container.getAsync<ActivationManager>(),
      );
    },
    dependsOn: [
      ApiClient,
      AssetManager,
      ActivatedAssetsCache,
      KomodoDefiLocalAuth,
      ActivationManager,
    ],
  );

  // Register shared activation coordinator
  container.registerSingletonAsync<SharedActivationCoordinator>(() async {
    final activationManager = await container.getAsync<ActivationManager>();
    final balanceManager = await container.getAsync<BalanceManager>();

    final coordinator = SharedActivationCoordinator(
      activationManager,
      await container.getAsync<KomodoDefiLocalAuth>(),
      activationPolicy: container<ActivationPolicy>(),
    );

    if (balanceManager.activationCoordinator == null) {
      balanceManager.setActivationCoordinator(coordinator);
    }

    return coordinator;
  }, dependsOn: [ActivationManager, BalanceManager, KomodoDefiLocalAuth]);

  // Register remaining managers
  container.registerSingletonAsync<PubkeyManager>(() async {
    final client = await container.getAsync<ApiClient>();
    final auth = await container.getAsync<KomodoDefiLocalAuth>();
    final activationCoordinator = await container
        .getAsync<SharedActivationCoordinator>();
    final pubkeyManager = PubkeyManager(client, auth, activationCoordinator);

    // Set the PubkeyManager on BalanceManager now that it's available
    final balanceManager = await container.getAsync<BalanceManager>();
    if (balanceManager.pubkeyManager == null) {
      balanceManager.setPubkeyManager(pubkeyManager);
    }

    return pubkeyManager;
  }, dependsOn: [ApiClient, KomodoDefiLocalAuth, SharedActivationCoordinator]);

  container.registerSingleton(
    AddressOperations(await container.getAsync<ApiClient>()),
  );

  container.registerSingletonAsync<MnemonicValidator>(() async {
    final validator = MnemonicValidator();
    await validator.init();
    return validator;
  });

  // Register market data dependencies using factory pattern
  await MarketDataBootstrap.register(
    container,
    config: config.marketDataConfig,
  );

  container.registerSingletonAsync<MessageSigningManager>(
    () async => MessageSigningManager(
      await container.getAsync<ApiClient>(),
      solanaCapabilities: config.solanaCapabilities,
      auth: await container.getAsync<KomodoDefiLocalAuth>(),
    ),
    dependsOn: [ApiClient, KomodoDefiLocalAuth],
  );

  container.registerSingletonAsync<MarketDataManager>(() async {
    final repositories = await MarketDataBootstrap.buildRepositoryList(
      container,
      config.marketDataConfig,
    );
    final manager = CexMarketDataManager(
      priceRepositories: repositories,
      selectionStrategy: container<RepositorySelectionStrategy>(),
    );
    await manager.init();
    return manager;
  }, dependsOn: MarketDataBootstrap.buildDependencies(config.marketDataConfig));

  container.registerSingletonAsync<FeeManager>(() async {
    final client = await container.getAsync<ApiClient>();
    return FeeManager(client);
  }, dependsOn: [ApiClient]);

  container.registerSingletonAsync<TradingManager>(() async {
    final client = await container.getAsync<ApiClient>();
    final eventStreamingManager = await container
        .getAsync<EventStreamingManager>();
    return TradingManager(
      client: client,
      eventStreamingManager: eventStreamingManager,
    );
  }, dependsOn: [ApiClient, EventStreamingManager]);

  container.registerSingletonAsync<RoutedSwapManager>(
    () async {
      final auth = await container.getAsync<KomodoDefiLocalAuth>();
      final client = await container.getAsync<ApiClient>();
      final assets = await container.getAsync<AssetManager>();
      final framework = await container.getAsync<KomodoDefiFramework>();
      return RoutedSwapManager(
        client: client,
        auth: auth,
        resolveAsset: (ticker) {
          final matches = assets.findAssetsByConfigId(ticker);
          return matches.isEmpty ? null : matches.first.id;
        },
        taskNudges: (taskId) => framework.streaming.taskEventsForId(taskId),
      );
    },
    dependsOn: [
      ApiClient,
      AssetManager,
      KomodoDefiFramework,
      KomodoDefiLocalAuth,
    ],
  );

  container.registerSingletonAsync<LegacyWithdrawalManager>(() async {
    final client = await container.getAsync<ApiClient>();
    return LegacyWithdrawalManager(client);
  }, dependsOn: [ApiClient]);

  if (config.persistTransactionHistory) {
    // Registered on the container - not handed around through shared state -
    // so [_wireWalletDeletionPurge] resolves the same store this container's
    // manager writes to, even when two SDK instances bootstrap concurrently.
    //
    // Acquired rather than constructed: the Hive box behind the default name
    // is process-global, so containers over the same box name must share one
    // store (one order index, refcounted close) instead of each adopting the
    // open box with an index of its own.
    container.registerSingletonAsync<HiveTransactionStorage>(() async {
      final auth = await container.getAsync<KomodoDefiLocalAuth>();
      return HiveTransactionStorage.acquire(
        policy: config.transactionHistoryCachePolicy,
        // Backstop for the deletion-time purge below, which can fail while
        // storage is degraded and is only logged when it does. Fails open: an
        // error or an empty result means "do not know", never
        // "delete everything".
        knownWalletNamespaces: () async => (await auth.getUsers())
            .map((user) => walletStorageNamespace(user.walletId))
            .toSet(),
      );
    }, dependsOn: [KomodoDefiLocalAuth]);
  }

  container.registerSingletonAsync<TransactionHistoryManager>(
    () async {
      final client = await container.getAsync<ApiClient>();
      final auth = await container.getAsync<KomodoDefiLocalAuth>();
      final assetProvider = await container.getAsync<AssetManager>();
      final pubkeys = await container.getAsync<PubkeyManager>();
      final activationCoordinator = await container
          .getAsync<SharedActivationCoordinator>();
      final eventStreamingManager = await container
          .getAsync<EventStreamingManager>();
      return TransactionHistoryManager(
        client,
        auth,
        assetProvider,
        activationCoordinator,
        pubkeyManager: pubkeys,
        eventStreamingManager: eventStreamingManager,
        storage: config.persistTransactionHistory
            ? await container.getAsync<HiveTransactionStorage>()
            : InMemoryTransactionStorage(
                policy: config.transactionHistoryCachePolicy,
              ),
        assetHistoryStorage: container<AssetHistoryStorage>(),
        gaslessCapabilities: container<GaslessCapabilityRegistry>(),
      );
    },
    dependsOn: [
      ApiClient,
      KomodoDefiLocalAuth,
      AssetManager,
      PubkeyManager,
      SharedActivationCoordinator,
      EventStreamingManager,
      if (config.persistTransactionHistory) HiveTransactionStorage,
    ],
  );

  container.registerSingletonAsync<WithdrawalManager>(
    () async {
      final client = await container.getAsync<ApiClient>();
      final assetProvider = await container.getAsync<AssetManager>();
      final feeManager = await container.getAsync<FeeManager>();
      final legacyManager = await container.getAsync<LegacyWithdrawalManager>();
      final auth = await container.getAsync<KomodoDefiLocalAuth>();
      final eventStreamingManager = await container
          .getAsync<EventStreamingManager>();
      final activationCoordinator = await container
          .getAsync<SharedActivationCoordinator>();
      final pubkeyManager = await container.getAsync<PubkeyManager>();
      return WithdrawalManager(
        client,
        assetProvider,
        feeManager,
        activationCoordinator,
        legacyManager,
        auth: auth,
        solanaCapabilities: config.solanaCapabilities,
        solanaWithdrawalJournal: container<SolanaWithdrawalJournal>(),
        gaslessCapabilities: container<GaslessCapabilityRegistry>(),
        pendingGaslessTransfers: container<PendingGaslessTransferRepository>(),
        eventStreamingManager: eventStreamingManager,
        freshSourceAddressResolver: (asset) async {
          final pubkeys = await pubkeyManager.getFreshPubkeys(asset);
          return {for (final key in pubkeys.keys) key.address};
        },
      );
    },
    dependsOn: [
      ApiClient,
      AssetManager,
      SharedActivationCoordinator,
      FeeManager,
      LegacyWithdrawalManager,
      KomodoDefiLocalAuth,
      EventStreamingManager,
      PubkeyManager,
    ],
  );

  container.registerSingletonAsync<SecurityManager>(
    () async {
      final client = await container.getAsync<ApiClient>();
      final auth = await container.getAsync<KomodoDefiLocalAuth>();
      final assetProvider = await container.getAsync<AssetManager>();
      final activationCoordinator = await container
          .getAsync<SharedActivationCoordinator>();
      return SecurityManager(
        client,
        auth,
        assetProvider,
        activationCoordinator,
        solanaCapabilities: config.solanaCapabilities,
      );
    },
    dependsOn: [
      ApiClient,
      KomodoDefiLocalAuth,
      AssetManager,
      SharedActivationCoordinator,
    ],
  );

  // Wait for all async singletons to initialize
  await container.allReady();

  await _wireWalletDeletionPurge(container);

  final deletionAuth = await container.getAsync<KomodoDefiLocalAuth>();
  final deletionAuthority = Object();
  deletionAuth.requireWalletDeletionReview(deletionAuthority);
  container.registerSingleton(
    WalletDeletionManager(
      readWallets: deletionAuth.getUsers,
      pendingTransfers: container<PendingGaslessTransferRepository>(),
      deleteWallet:
          ({required walletName, required password, required validateTarget}) =>
              deletionAuth.deleteWallet(
                walletName: walletName,
                password: password,
                permit: deletionAuth.authorizeWalletDeletion(
                  deletionAuthority,
                  validateTarget,
                ),
              ),
    ),
  );

  stopwatch.stop();
  log(
    'Bootstrap: Dependency injection setup completed in ${stopwatch.elapsedMilliseconds}ms',
    name: 'Bootstrap',
  );
}
