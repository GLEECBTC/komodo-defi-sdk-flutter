import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_framework/komodo_defi_framework.dart';
import 'package:komodo_defi_local_auth/komodo_defi_local_auth.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

import 'support/fake_kdf_engine.dart';
import 'support/source_assets.dart';

void main() {
  useSourceAssets(TestWidgetsFlutterBinding.ensureInitialized());

  for (final finishBeforeSignIn in [false, true]) {
    final refresh = finishBeforeSignIn ? 'completed' : 'pending';
    test(
      'the wallet list and a sign-in start with a $refresh refresh',
      () async {
        final remote = Completer<List<String>>();
        var requests = 0;
        final peers = StartupSeedNodes(
          fetchRemote: () {
            requests++;
            return remote.future;
          },
        );
        seedStoredUsers([verifiedUser()]);
        final engine = FakeKdfEngine(activeWallet: null)..running = false;
        final auth = KomodoDefiLocalAuth(
          kdf: frameworkFor(engine),
          hostConfig: testHostConfig,
          loadSeedNodes: peers.load,
        );
        addTearDown(auth.dispose);
        await auth.ensureInitialized();
        expect(requests, 0);

        expect((await auth.getUsers()).single.walletId.name, testWalletName);
        expect(requests, 1, reason: 'the wallet list start refreshes');
        expect(remote.isCompleted, isFalse);
        final bundled = await SeedNodeService.loadBundledSeedNodes();
        expect(engine.starts.single['seednodes'], bundled);
        const updated = ['peer.example.com'];
        if (finishBeforeSignIn) {
          remote.complete(updated);
          await pumpEventQueue();
        }

        final user = await auth.signIn(
          walletName: testWalletName,
          password: testPassword,
        );
        expect(user.walletId.name, testWalletName);
        expect(engine.starts, hasLength(2));
        expect(engine.starts.first['seednodes'], bundled);
        expect(
          engine.starts.last['seednodes'],
          finishBeforeSignIn ? updated : bundled,
        );
        for (final start in engine.starts) {
          expect(start['netid'], kDefaultNetId);
        }
        expect(
          requests,
          finishBeforeSignIn ? 2 : 1,
          reason: 'a sign-in shares a pending refresh or starts the next one',
        );
        if (!finishBeforeSignIn) {
          remote.completeError(StateError('offline'));
          await pumpEventQueue();
          expect((await auth.currentUser)?.walletId.name, testWalletName);
        }
      },
    );
  }
}
