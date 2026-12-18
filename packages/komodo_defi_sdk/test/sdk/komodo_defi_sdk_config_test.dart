import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_framework/komodo_defi_framework.dart'
    show SeedNodeService;
import 'package:komodo_defi_sdk/komodo_defi_sdk.dart';
import 'package:komodo_defi_sdk/src/bootstrap.dart' show seedNodeLoaderFor;
import 'package:komodo_defi_types/komodo_defi_types.dart'
    show KdfDesktopDataDirectory;

void main() {
  group('KomodoDefiSdkConfig.desktopDataDirectory', () {
    final directory = KdfDesktopDataDirectory(
      windowsFolder: 'Gleec',
      linuxFolder: 'com.gleec.GleecDEX',
    );

    test('defaults to Documents/.kdf', () {
      expect(const KomodoDefiSdkConfig().desktopDataDirectory, isNull);
    });

    test('survives an unrelated copy', () {
      final config = KomodoDefiSdkConfig(desktopDataDirectory: directory);
      expect(
        config.copyWith(maxPreActivationAttempts: 1).desktopDataDirectory,
        directory,
      );
    });

    test('can be set by a copy', () {
      expect(
        const KomodoDefiSdkConfig()
            .copyWith(desktopDataDirectory: directory)
            .desktopDataDirectory,
        directory,
      );
    });
  });

  group('KomodoDefiSdkConfig.lifiProxyUrl', () {
    const url = 'https://swap.example.com/lifi';

    test('defaults to the public API', () {
      expect(const KomodoDefiSdkConfig().lifiProxyUrl, isNull);
    });

    test('survives an unrelated copy', () {
      const config = KomodoDefiSdkConfig(lifiProxyUrl: url);
      expect(config.copyWith(maxPreActivationAttempts: 1).lifiProxyUrl, url);
    });

    test('can be set by a copy', () {
      expect(
        const KomodoDefiSdkConfig().copyWith(lifiProxyUrl: url).lifiProxyUrl,
        url,
      );
    });
  });

  group('KomodoDefiSdkConfig.refreshSeedNodesInBackground', () {
    const enabled = KomodoDefiSdkConfig(refreshSeedNodesInBackground: true);

    test('defaults to waiting for the remote list', () {
      expect(const KomodoDefiSdkConfig().refreshSeedNodesInBackground, isFalse);
    });

    test('survives an unrelated copy', () {
      expect(
        enabled
            .copyWith(maxPreActivationAttempts: 1)
            .refreshSeedNodesInBackground,
        isTrue,
      );
    });

    test('can be set and cleared by a copy', () {
      final set = const KomodoDefiSdkConfig().copyWith(
        refreshSeedNodesInBackground: true,
      );
      expect(set.refreshSeedNodesInBackground, isTrue);
      expect(
        set
            .copyWith(refreshSeedNodesInBackground: false)
            .refreshSeedNodesInBackground,
        isFalse,
      );
    });

    test('applies only to an engine the SDK starts', () {
      final local = LocalConfig(https: false, rpcPassword: 'test-rpc');
      final remote = RemoteConfig(
        ipAddress: '192.0.2.1',
        port: 7783,
        rpcPassword: 'test-rpc',
        https: true,
      );
      expect(
        seedNodeLoaderFor(const KomodoDefiSdkConfig(), local),
        same(SeedNodeService.fetchSeedNodes),
      );
      expect(
        seedNodeLoaderFor(enabled, remote),
        same(SeedNodeService.fetchSeedNodes),
      );
      final loader = seedNodeLoaderFor(enabled, local);
      expect(loader, isNot(same(SeedNodeService.fetchSeedNodes)));
      expect(
        seedNodeLoaderFor(enabled, local),
        isNot(loader),
        reason: 'SDK instances share no peer state',
      );
    });
  });
}
