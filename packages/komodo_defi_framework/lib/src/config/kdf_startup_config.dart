// Imports
// ignore_for_file: unused_element

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:komodo_defi_framework/src/config/data_directory/kdf_desktop_data_location.dart';
import 'package:komodo_defi_framework/src/config/data_directory/kdf_desktop_data_location_stub.dart'
    if (dart.library.io) 'package:komodo_defi_framework/src/config/data_directory/kdf_desktop_data_location_native.dart';
import 'package:komodo_defi_framework/src/config/event_streaming_config.dart';
import 'package:komodo_defi_framework/src/config/kdf_startup_catalog.dart';
import 'package:komodo_defi_framework/src/config/seed_node_validator.dart';
import 'package:komodo_defi_framework/src/native/backup_exclusion.dart';
import 'package:komodo_defi_framework/src/native/backup_exclusion_stub.dart'
    if (dart.library.io) 'package:komodo_defi_framework/src/native/backup_exclusion_native.dart';
import 'package:komodo_defi_framework/src/services/seed_node_service.dart'
    show SeedNodeLoader, SeedNodeService;
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class KdfStartupConfig {
  KdfStartupConfig._({
    required this.walletName,
    required this.walletPassword,
    required this.rpcPassword,
    required this.coins,
    required this.allowWeakPassword,
    required this.netid,
    required this.gui,
    required this.https,
    required this.seed,
    required this.dbDir,
    required this.userHome,
    required this.rpcIp,
    required this.rpcPort,
    required this.rpcLocalOnly,
    required this.hdAccountId,
    required this.allowRegistrations,
    required this.enableHd,
    required this.seedNodes,
    required this.disableP2p,
    required this.iAmSeed,
    required this.isBootstrapNode,
    required this.eventStreamingConfiguration,
    required this.lifiProxyUrl,
    required this.lifiIntegrator,
  }) {
    SeedNodeValidator.validate(
      seedNodes: seedNodes,
      disableP2p: disableP2p,
      iAmSeed: iAmSeed,
      isBootstrapNode: isBootstrapNode,
    );
    _validateLifiProxyUrl(lifiProxyUrl, disableP2p: disableP2p);
  }

  final String? walletName;
  final String? walletPassword;
  final String? seed;
  final String rpcPassword;
  final String? dbDir;
  final String? userHome;
  final String? rpcIp;
  final int? rpcPort;
  final bool? rpcLocalOnly;
  final bool allowWeakPassword;
  final int netid;
  final int? hdAccountId;
  final String gui;
  final bool https;
  final bool allowRegistrations;
  final bool? enableHd;
  final List<String>? seedNodes;
  final bool? disableP2p;
  final bool? iAmSeed;
  final bool? isBootstrapNode;
  final EventStreamingConfiguration? eventStreamingConfiguration;

  /// Komodo proxy URL for routed swaps' LI.FI requests, written to the conf as
  /// `lifi_proxy_url`; null or empty keeps KDF on LI.FI's public API with no
  /// key. KDF signs each proxy request with its P2P key, so P2P must stay on.
  /// The LI.FI key lives on the proxy and never in a client.
  final String? lifiProxyUrl;

  /// Optional LI.FI commission policy, enforced by KDF for every quote.
  final LifiIntegratorConfig? lifiIntegrator;

  // Either a list of coin JSON objects or a string of the path to a file
  // containing a list of coin JSON objects.
  final dynamic coins;

  static Future<KdfStartupConfig> generateWithDefaults({
    required String walletName,
    required String walletPassword,
    required bool? enableHd,
    String? rpcPassword,
    String? coinsPath,
    String? seed,
    String? dbDir,
    String? userHome,
    String? rpcIp,
    int? hdAccountId,
    bool allowWeakPassword = false,
    int rpcPort = 7783,
    int netid = kDefaultNetId,
    String gui = 'komodo-defi-flutter-auth',
    bool https = false,
    bool rpcLocalOnly = true,
    bool allowRegistrations = true,
    List<String>? seedNodes,
    bool? disableP2p,
    bool? iAmSeed,
    bool? isBootstrapNode,
    EventStreamingConfiguration? eventStreamingConfiguration,
    String? lifiProxyUrl,
    LifiIntegratorConfig? lifiIntegrator,
    KdfDesktopDataDirectory? desktopDataDirectory,
    KdfStartupCatalog catalog = KdfStartupCatalog.bundled,
  }) async {
    assert(
      !kIsWeb || userHome == null && dbDir == null,
      'Web does not support userHome or dbDir',
    );
    assert(
      [walletName, walletPassword].every((e) => e.isNotEmpty),
      'Wallet name and password must not be empty',
    );

    final (String? userHomePath, String? dbPath) = await _getAndSetupUserHome(
      userHome: userHome,
      dbHome: dbDir,
      desktopDataDirectory: desktopDataDirectory,
      rpcPort: rpcPort,
    );

    assert(
      hdAccountId == null,
      'HD Account ID is not supported yet in the SDK. '
      'Use at your own risk.',
    );

    // Validate seed node configuration before creating the object
    SeedNodeValidator.validate(
      seedNodes: seedNodes,
      disableP2p: disableP2p,
      iAmSeed: iAmSeed,
      isBootstrapNode: isBootstrapNode,
    );

    return KdfStartupConfig._(
      walletName: walletName,
      walletPassword: walletPassword,
      rpcPassword: rpcPassword ?? SecurityUtils.generatePasswordSecure(32),
      seed: seed,
      dbDir: dbPath,
      userHome: userHomePath,
      allowWeakPassword: allowWeakPassword,
      netid: netid,
      gui: gui,
      coins: coinsPath ?? await _fetchCoinsData(catalog),
      https: https,
      seedNodes: seedNodes,
      disableP2p: disableP2p,
      iAmSeed: iAmSeed,
      isBootstrapNode: isBootstrapNode,
      rpcIp: rpcIp,
      rpcPort: rpcPort,
      rpcLocalOnly: rpcLocalOnly,
      hdAccountId: hdAccountId,
      allowRegistrations: allowRegistrations,
      enableHd: enableHd,
      eventStreamingConfiguration:
          eventStreamingConfiguration ??
          EventStreamingConfiguration.defaultConfig(),
      lifiProxyUrl: lifiProxyUrl,
      lifiIntegrator: lifiIntegrator,
    );
  }

  /// Keeps the KDF data directory out of device backups on every start.
  @visibleForTesting
  static BackupExclusion backupExclusion = platformBackupExclusion();

  /// Finds KDF's data directory on Windows and Linux, moving it out of
  /// Documents the first time. See [KdfDesktopDataDirectory].
  @visibleForTesting
  static KdfDesktopDataResolver desktopDataResolver =
      platformKdfDesktopDataResolver();

  static Future<(String? home, String? dbDir)> _getAndSetupUserHome({
    required int rpcPort,
    String? userHome,
    String? dbHome,
    KdfDesktopDataDirectory? desktopDataDirectory,
  }) async {
    if (kIsWeb) return (null, null);

    final desktopDir =
        userHome == null && dbHome == null && desktopDataDirectory != null
        ? await desktopDataResolver(desktopDataDirectory, rpcPort)
        : null;
    final home =
        userHome ??
        (desktopDir != null
            ? path.dirname(desktopDir)
            : (await getApplicationDocumentsDirectory()).path);
    final dbDir = dbHome ?? desktopDir ?? path.join(home, '.kdf');

    // ignore: avoid_slow_async_io
    if (!await Directory(dbDir).exists()) {
      await Directory(dbDir).create(recursive: true);
    }
    // KDF keeps each wallet's password-encrypted seed here. Marking it again
    // at every start restores the flag if the directory was replaced.
    backupExclusion(dbDir);

    return (home, dbDir);
  }

  /// [loadSeedNodes] supplies the seed nodes. The default waits for the
  /// remote list and falls back to the bundled one.
  static Future<KdfStartupConfig> noAuthStartup({
    String? rpcPassword,
    String? rpcIp,
    int rpcPort = 7783,
    EventStreamingConfiguration? eventStreamingConfiguration,
    String? lifiProxyUrl,
    LifiIntegratorConfig? lifiIntegrator,
    KdfDesktopDataDirectory? desktopDataDirectory,
    KdfStartupCatalog catalog = KdfStartupCatalog.bundled,
    SeedNodeLoader loadSeedNodes = SeedNodeService.fetchSeedNodes,
  }) async {
    final (String? home, String? dbDir) = await _getAndSetupUserHome(
      desktopDataDirectory: desktopDataDirectory,
      rpcPort: rpcPort,
    );

    final (seedNodes: seeds, netId: netId) = await loadSeedNodes();

    return KdfStartupConfig._(
      walletName: null,
      walletPassword: null,
      seed: null,
      rpcPassword: rpcPassword ?? SecurityUtils.generatePasswordSecure(32),
      userHome: home,
      dbDir: dbDir,
      allowWeakPassword: true,
      netid: netId,
      gui: 'komodo-defi-flutter-auth',
      coins: await _fetchCoinsData(catalog),
      https: false,
      rpcIp: rpcIp,
      rpcPort: rpcPort,
      rpcLocalOnly: true,
      hdAccountId: null,
      allowRegistrations: false,
      enableHd: false,
      disableP2p: false,
      seedNodes: seeds,
      iAmSeed: false,
      isBootstrapNode: false,
      eventStreamingConfiguration:
          eventStreamingConfiguration ??
          EventStreamingConfiguration.defaultConfig(),
      lifiProxyUrl: lifiProxyUrl,
      lifiIntegrator: lifiIntegrator,
    );
  }

  /// KDF does not check `lifi_proxy_url` when it starts, so a bad value would
  /// otherwise surface much later, as failed quotes. KDF appends `/` and then
  /// `v1/<endpoint>`, so a query or fragment would swallow that slash and drop
  /// the last path segment; a browser refuses a URL with credentials. The
  /// value is not echoed in the error because it may hold those credentials.
  /// Without P2P, KDF has no key to sign with and fails every routed swap.
  static void _validateLifiProxyUrl(String? url, {required bool? disableP2p}) {
    if (url == null || url.isEmpty) return;
    if (disableP2p ?? false) {
      throw ArgumentError(
        'A LI.FI proxy needs P2P: KDF signs its requests with the P2P key',
        'lifiProxyUrl',
      );
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ArgumentError(
        'Must be an http(s) URL without credentials, query or fragment',
        'lifiProxyUrl',
      );
    }
  }

  JsonMap encodeStartParams() {
    return {
      'mm2': 1,
      'allow_weak_password': allowWeakPassword,
      'rpc_password': rpcPassword,
      'netid': netid,
      'gui': gui,
      if (walletPassword?.isNotEmpty ?? false)
        'wallet_password': walletPassword,
      if (walletName?.isNotEmpty ?? false) 'wallet_name': walletName,
      if (seed?.isNotEmpty ?? false) 'passphrase': seed,
      if (dbDir != null) 'dbdir': dbDir,
      if (userHome != null) 'userhome': userHome,
      if (rpcIp != null) 'rpcip': rpcIp,
      if (rpcPort != null) 'rpcport': rpcPort,
      if (rpcLocalOnly != null) 'rpc_local_only': rpcLocalOnly,
      'allow_registrations': allowRegistrations,
      if (enableHd != null) 'enable_hd': enableHd,
      if (hdAccountId != null) 'hd_account_id': hdAccountId,
      'https': https,
      'coins': coins,
      // 'use_trading_proto_v2': true,
      if (seedNodes != null && seedNodes!.isNotEmpty) 'seednodes': seedNodes,
      if (disableP2p != null) 'disable_p2p': disableP2p,
      if (iAmSeed != null) 'i_am_seed': iAmSeed,
      if (isBootstrapNode != null) 'is_bootstrap_node': isBootstrapNode,
      if (eventStreamingConfiguration != null)
        'event_streaming_configuration': eventStreamingConfiguration!.toJson(),
      if (lifiProxyUrl?.isNotEmpty ?? false) 'lifi_proxy_url': lifiProxyUrl,
      if (lifiIntegrator != null) 'lifi_integrator': lifiIntegrator!.toJson(),
    };
  }

  /// One read per catalog per process, as before catalogs could be injected:
  /// the bundled catalog is still read once, and one SDK's fixture catalog
  /// can no longer become the next SDK's KDF coins.
  static final Map<KdfStartupCatalog, JsonList> _memoizedCoins = {};

  static Future<JsonList> _fetchCoinsData(KdfStartupCatalog catalog) async =>
      _memoizedCoins[catalog] ??= await catalog.loadCoins();
}
