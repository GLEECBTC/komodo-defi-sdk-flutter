import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:komodo_coin_updates/komodo_coin_updates.dart';
import 'package:komodo_defi_framework/src/config/kdf_logging_config.dart';
import 'package:komodo_defi_framework/src/config/seed_node_validator.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

/// Supplies the seed nodes and net ID for one engine start.
typedef SeedNodeLoader =
    Future<({List<String> seedNodes, int netId})> Function();

/// Service class responsible for fetching and managing seed nodes.
///
/// This class follows the Single Responsibility Principle by focusing
/// solely on seed node acquisition and management.
class SeedNodeService {
  static const String _packageName = 'komodo_defi_framework';
  static const String _seedNodesAssetPath = 'assets/config/seed_nodes.json';

  /// Gets the runtime configuration for seed node updates.
  ///
  /// This method loads the appropriate configuration for fetching seed nodes,
  /// following the same pattern as other update managers in the framework.
  static Future<AssetRuntimeUpdateConfig> _getRuntimeConfig() async {
    final configRepository = AssetRuntimeUpdateConfigRepository();
    return await configRepository.tryLoad() ?? const AssetRuntimeUpdateConfig();
  }

  /// The remote seed-node list, without fallbacks.
  static Future<List<String>> _fetchRemote({bool filterForWeb = kIsWeb}) async {
    final result = await SeedNodeUpdater.fetchSeedNodes(
      filterForWeb: filterForWeb,
      config: await _getRuntimeConfig(),
    );
    // The updater keeps only kDefaultNetId nodes, like the bundled loader.
    return SeedNodeUpdater.seedNodesToStringList(result.seedNodes);
  }

  /// Fetches seed nodes from the remote configuration with fallback to
  /// bundled defaults.
  ///
  /// This method attempts to fetch the latest seed nodes from the Komodo
  /// Platform repository and converts them to the string format expected by
  /// the KDF startup configuration.
  ///
  /// Returns a list of seed node host addresses. If fetching fails, falls back
  /// to the bundled seed node asset, then to the hardcoded emergency seed list.
  static Future<({List<String> seedNodes, int netId})> fetchSeedNodes({
    bool filterForWeb = kIsWeb,
  }) async {
    try {
      return (
        seedNodes: await _fetchRemote(filterForWeb: filterForWeb),
        netId: kDefaultNetId,
      );
    } catch (e) {
      if (KdfLoggingConfig.verboseLogging) {
        debugPrint('Remote peer configuration fetch failed');
        debugPrint('WARN Falling back to bundled seed nodes');
      }

      try {
        final fallbackNodes = await loadBundledSeedNodes(
          filterForWeb: filterForWeb,
        );
        return (seedNodes: fallbackNodes, netId: kDefaultNetId);
      } catch (fallbackError) {
        if (KdfLoggingConfig.verboseLogging) {
          debugPrint('Bundled peer configuration load failed');
          debugPrint('WARN Falling back to emergency seed nodes');
        }

        return (
          seedNodes: SeedNodeValidator.getDefaultSeedNodes(),
          netId: kDefaultNetId,
        );
      }
    }
  }

  /// Loads bundled seed nodes from the framework asset package.
  ///
  /// The bundled asset is filtered the same way as the remote source:
  /// only the current [kDefaultNetId] is accepted, and on web only WSS nodes
  /// are kept.
  static Future<List<String>> loadBundledSeedNodes({
    bool filterForWeb = kIsWeb,
    AssetBundle? bundle,
  }) async {
    const assetKey = 'packages/$_packageName/$_seedNodesAssetPath';
    final content = await (bundle ?? rootBundle).loadString(assetKey);
    var seedNodes = SeedNode.fromJsonList(
      jsonListFromString(content),
    ).where((node) => node.netId == kDefaultNetId).toList();

    if (filterForWeb && kIsWeb) {
      seedNodes = seedNodes.where((node) => node.wss).toList();
    }

    if (seedNodes.isEmpty) {
      throw Exception('No bundled seed nodes found for netid $kDefaultNetId');
    }

    return SeedNodeUpdater.seedNodesToStringList(seedNodes);
  }

  /// Gets seed nodes based on configuration preferences.
  ///
  /// This is a convenience method that determines the appropriate seed nodes
  /// based on P2P settings and provided seed nodes.
  ///
  /// Returns:
  /// - `null` if P2P is disabled
  /// - Provided [seedNodes] if they are specified
  /// - Remote seed nodes if [fetchRemote] is true
  /// - Default seed nodes as fallback
  static Future<List<String>?> getSeedNodes({
    List<String>? seedNodes,
    bool? disableP2p,
    bool fetchRemote = true,
  }) async {
    // If P2P is disabled, no seed nodes are needed
    if (disableP2p ?? false) {
      return null;
    }

    // Use explicitly provided seed nodes if available
    if (seedNodes != null && seedNodes.isNotEmpty) {
      return seedNodes;
    }

    // Fetch remote seed nodes or use defaults
    if (fetchRemote) {
      final result = await fetchSeedNodes();
      return result.seedNodes;
    }

    try {
      return await loadBundledSeedNodes();
    } catch (_) {
      return SeedNodeValidator.getDefaultSeedNodes();
    }
  }
}

/// A [SeedNodeLoader] that starts the engine without waiting for the network.
///
/// [load] answers with the last list a refresh fetched or, before the first
/// refresh succeeds, with the bundled list. Each call also starts a refresh of
/// the remote list in the background unless one is already running, so there
/// is at most one request at a time. A failed or empty refresh keeps the last
/// good list. [load] waits for the remote list only when the bundled list is
/// missing, broken or empty, and falls back to the emergency default if that
/// fails too.
///
/// A refresh never changes a running engine; the next start uses it. Keep one
/// instance per SDK, so that starts share refreshes while separate SDK
/// instances share nothing.
final class StartupSeedNodes {
  StartupSeedNodes({
    this._loadBundled = SeedNodeService.loadBundledSeedNodes,
    this._fetchRemote = SeedNodeService._fetchRemote,
  });

  final Future<List<String>> Function() _loadBundled;
  final Future<List<String>> Function() _fetchRemote;
  Future<void>? _inFlight;
  List<String>? _latest;

  /// The seed nodes for the next engine start.
  Future<({List<String> seedNodes, int netId})> load() async {
    final refresh = _inFlight ??= _refresh().whenComplete(
      () => _inFlight = null,
    );
    final cached = _latest;
    if (cached != null) return (seedNodes: cached, netId: kDefaultNetId);
    try {
      final bundled = await _loadBundled();
      if (bundled.isNotEmpty) {
        return (seedNodes: _latest ?? bundled, netId: kDefaultNetId);
      }
    } on Object {
      // A missing or broken bundle still tries the remote list before the
      // emergency default.
    }
    await refresh;
    return (
      seedNodes: _latest ?? SeedNodeValidator.getDefaultSeedNodes(),
      netId: kDefaultNetId,
    );
  }

  Future<void> _refresh() async {
    try {
      final nodes = await _fetchRemote();
      if (nodes.isNotEmpty) _latest = List.unmodifiable(nodes);
    } on Object {
      // A late failure must neither discard good peers nor fail a start.
      if (KdfLoggingConfig.verboseLogging) {
        debugPrint('Background peer configuration refresh failed');
      }
    }
  }
}
