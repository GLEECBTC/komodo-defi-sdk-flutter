import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_types/komodo_defi_types.dart';

import 'support/fake_kdf_engine.dart';
import 'support/source_assets.dart';

void main() {
  useSourceAssets(TestWidgetsFlutterBinding.ensureInitialized());

  test('the same wallet keeps its engine, switching stops it once', () async {
    const other = 'other-wallet';
    seedStoredUsers([verifiedUser(), verifiedUser(other)]);
    final engine = FakeKdfEngine(wallets: [testWalletName, other]);
    final service = authServiceFor(engine);
    addTearDown(service.dispose);

    Future<KdfUser> signIn(String name) => service.signIn(
      walletName: name,
      password: testPassword,
      options: testHdOptions,
    );

    expect((await signIn(testWalletName)).walletId.name, testWalletName);
    expect(engine.stops, 0);
    expect(engine.starts, isEmpty);
    expect((await signIn(other)).walletId.name, other);
    expect(engine.stops, 1);
    expect(engine.starts.single['wallet_name'], other);
  });

  test('a failed stop prevents starting the next wallet', () async {
    seedStoredUsers([verifiedUser()]);
    final engine = FakeKdfEngine(activeWallet: null)
      ..beforeStop = () async => throw StateError('stop failed');
    final service = authServiceFor(engine);
    addTearDown(() async {
      engine.beforeStop = null;
      await service.dispose();
    });

    await expectLater(
      service.signIn(
        walletName: testWalletName,
        password: testPassword,
        options: testHdOptions,
      ),
      throwsStateError,
    );
    expect(engine.stops, 1);
    expect(engine.starts, isEmpty);
  });

  test(
    'registration stops the catalog engine, then starts the wallet',
    () async {
      seedStoredUsers(const []);
      final engine = FakeKdfEngine(wallets: [], activeWallet: null);
      final startsAtEachStop = <int>[];
      engine.beforeStop = () async =>
          startsAtEachStop.add(engine.starts.length);
      final service = authServiceFor(engine);
      addTearDown(service.dispose);

      final user = await service.register(
        walletName: 'new-wallet',
        password: testPassword,
      );

      expect(user.walletId.name, 'new-wallet');
      expect(startsAtEachStop, [0], reason: 'one stop, before the start');
      expect(engine.starts.single['wallet_name'], 'new-wallet');
    },
  );
}
