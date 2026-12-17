import 'dart:async';

import 'package:flutter/services.dart' show AssetBundle, ByteData;
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_framework/src/config/seed_node_validator.dart';
import 'package:komodo_defi_framework/src/services/seed_node_service.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

class _FakeBundle extends AssetBundle {
  _FakeBundle(this.map);

  final Map<String, String> map;

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      map[key] ?? (throw StateError('Asset not found: $key'));

  @override
  void evict(String key) {}
}

void main() {
  group('StartupSeedNodes', () {
    test('starts share one stalled refresh, then use its result', () async {
      final remote = Completer<List<String>>();
      var requests = 0;
      final peers = StartupSeedNodes(
        loadBundled: () async => ['bundled'],
        fetchRemote: () {
          requests++;
          return remote.future;
        },
      );
      expect(requests, 0);

      final starts = await Future.wait([peers.load(), peers.load()]);
      expect(requests, 1);
      expect(remote.isCompleted, isFalse);
      for (final config in starts) {
        expect(config.netId, kDefaultNetId);
        expect(config.seedNodes, ['bundled']);
      }

      final updated = ['updated'];
      remote.complete(updated);
      await pumpEventQueue();
      updated.clear();
      expect((await peers.load()).seedNodes, ['updated']);
      expect(starts.first.seedNodes, ['bundled']);
    });

    test(
      'a late failure is contained, retries and keeps the last good list',
      () async {
        final failure = Completer<List<String>>();
        var attempts = 0;
        final peers = StartupSeedNodes(
          loadBundled: () async => ['local'],
          fetchRemote: () async => switch (++attempts) {
            1 => failure.future,
            2 => ['fresh'],
            3 => throw StateError('offline'),
            _ => <String>[],
          },
        );
        expect((await peers.load()).seedNodes, ['local']);
        failure.completeError(StateError('offline'));
        await pumpEventQueue();
        await peers.load();
        await pumpEventQueue();
        expect((await peers.load()).seedNodes, ['fresh']);
        await pumpEventQueue();
        expect((await peers.load()).seedNodes, ['fresh']);
        await pumpEventQueue();
        expect((await peers.load()).seedNodes, ['fresh']);
        expect(attempts, 5);
      },
    );

    test(
      'a broken bundle waits for the remote list, then the emergency default',
      () async {
        final remote = Completer<List<String>>();
        final peers = StartupSeedNodes(
          loadBundled: () async => throw const FormatException(),
          fetchRemote: () => remote.future,
        );
        final pending = peers.load();
        await pumpEventQueue();
        remote.complete(['remote']);
        expect((await pending).seedNodes, ['remote']);

        final offline = StartupSeedNodes(
          loadBundled: () async => [],
          fetchRemote: () async => throw StateError('offline'),
        );
        expect(
          (await offline.load()).seedNodes,
          SeedNodeValidator.getDefaultSeedNodes(),
        );
      },
    );
  });

  group('SeedNodeService.loadBundledSeedNodes', () {
    test('filters bundled seed nodes by the current net id', () async {
      final bundle = _FakeBundle({
        'packages/komodo_defi_framework/assets/config/seed_nodes.json': '''
[
  {
    "name": "seed-node-1",
    "host": "seed01.kmdefi.net",
    "type": "domain",
    "wss": true,
    "netid": 6133,
    "contact": [{"email": ""}]
  },
  {
    "name": "seed-node-2",
    "host": "seed02.kmdefi.net",
    "type": "domain",
    "wss": true,
    "netid": 8762,
    "contact": [{"email": ""}]
  }
]
''',
      });

      final seedNodes = await SeedNodeService.loadBundledSeedNodes(
        bundle: bundle,
      );

      expect(seedNodes, equals(const ['seed01.kmdefi.net']));
    });
  });
}
