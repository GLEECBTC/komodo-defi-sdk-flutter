import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_device_vault/komodo_device_vault.dart';

const _key = 'immutable-entry.credential';
const _prompts = DeviceVaultPrompts(
  unlock: 'Unlock',
  protect: 'Protect',
  enableBiometrics: 'Biometrics',
  screenLockDescription: 'Screen lock',
  usePin: 'PIN',
);
const _sentPrompts = {
  'unlock': 'Unlock',
  'protect': 'Protect',
  'enableBiometrics': 'Biometrics',
  'screenLockDescription': 'Screen lock',
  'usePin': 'PIN',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('channel calls', () {
    const channel = MethodChannel('test/device-vault');
    final calls = <MethodCall>[];
    late Object? Function(MethodCall) reply;
    late DeviceVault vault;

    setUp(() {
      calls.clear();
      reply = (_) => null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return reply(call);
      });
      vault = DeviceVault(prompts: _prompts, channel: channel);
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('keyed calls carry their arguments and the prompts', () async {
      await vault.write(_key, 'value', requireAuthentication: true);
      await vault.write(
        _key,
        'value',
        requireAuthentication: true,
        reason: 'R',
      );
      await vault.read(
        _key,
        reason: 'Confirm',
        requireAuthentication: true,
        purpose: 'verifyWrite',
      );
      await vault.read(_key, reason: 'Unlock wallet');
      await vault.prepareDelete(_key, reason: 'Remove');
      await vault.delete(_key, authorization: 'token');
      await vault.delete(_key);
      await vault.repairInvalidated(_key, 'value');
      expect(
        [
          for (final call in calls) [call.method, call.arguments],
        ],
        [
          [
            'write',
            {
              'key': _key,
              'value': 'value',
              'requireAuthentication': true,
              'prompts': _sentPrompts,
            },
          ],
          [
            'write',
            {
              'key': _key,
              'value': 'value',
              'requireAuthentication': true,
              'reason': 'R',
              'prompts': _sentPrompts,
            },
          ],
          [
            'read',
            {
              'key': _key,
              'reason': 'Confirm',
              'requireAuthentication': true,
              'purpose': 'verifyWrite',
              'prompts': _sentPrompts,
            },
          ],
          [
            'read',
            {
              'key': _key,
              'reason': 'Unlock wallet',
              'requireAuthentication': false,
              'prompts': _sentPrompts,
            },
          ],
          [
            'prepareDelete',
            {'key': _key, 'reason': 'Remove', 'prompts': _sentPrompts},
          ],
          [
            'delete',
            {'key': _key, 'authorization': 'token', 'prompts': _sentPrompts},
          ],
          [
            'delete',
            {'key': _key, 'prompts': _sentPrompts},
          ],
          [
            'repairInvalidated',
            {
              'key': _key,
              'value': 'value',
              'requireAuthentication': true,
              'prompts': _sentPrompts,
            },
          ],
        ],
      );
    });

    test('calls without arguments send none', () async {
      reply = (call) => switch (call.method) {
        'capabilities' => {
          'available': true,
          'protection': 'osAccountProtected',
        },
        _ => null,
      };
      await vault.capabilities();
      await vault.cancel();
      expect(await vault.installScope(), isNull);
      expect(
        [
          for (final call in calls) [call.method, call.arguments],
        ],
        [
          ['capabilities', null],
          ['cancel', null],
          ['installScope', null],
        ],
      );
    });

    test('capabilities name the unlock method, or the device', () async {
      var method = 'faceId';
      reply = (_) => {
        'available': true,
        'protection': 'authenticationBound',
        'deviceAuthentication': true,
        'unlockMethod': method,
      };
      final faceId = await vault.capabilities();
      expect(faceId.available, isTrue);
      expect(faceId.protection, DeviceVaultProtection.authenticationBound);
      expect(faceId.deviceAuthentication, isTrue);
      expect(faceId.unlockMethod, DeviceUnlockMethod.faceId);
      for (final name in ['touchId', 'fingerprint', 'screenLock', 'device']) {
        method = name;
        expect((await vault.capabilities()).unlockMethod.name, name);
      }
      method = 'retina';
      expect(
        (await vault.capabilities()).unlockMethod,
        DeviceUnlockMethod.device,
      );
      reply = (_) => {'available': true, 'protection': 'authenticationBound'};
      expect(
        (await vault.capabilities()).unlockMethod,
        DeviceUnlockMethod.device,
      );
    });

    test('an unknown protection or no answer is an invalid response', () async {
      reply = (_) => {'available': true, 'protection': 'passkey'};
      await expectLater(vault.capabilities(), _fails(.invalidResponse));
      reply = (_) => null;
      await expectLater(vault.capabilities(), _fails(.invalidResponse));
    });

    test('metadata describes a record or its absence', () async {
      reply = (_) => {
        'protection': 'recentDeviceAuthenticationBound',
        'enrolled': true,
        'revision': 3,
      };
      final record = (await vault.metadata(_key))!;
      expect(
        record.protection,
        DeviceVaultProtection.recentDeviceAuthenticationBound,
      );
      expect(record.enrolled, isTrue);
      expect(record.revision, 3);
      reply = (_) => null;
      expect(await vault.metadata(_key), isNull);
    });

    test('password save outcomes map by name', () async {
      for (final outcome in PasswordSaveOutcome.values) {
        reply = (_) => outcome.name;
        expect(
          await vault.savePassword(username: 'u', password: 'p', title: 't'),
          outcome,
        );
      }
      reply = (_) => 'offered';
      expect(
        await vault.savePassword(username: 'u', password: 'p', title: 't'),
        PasswordSaveOutcome.unknown,
      );
    });

    test('the install scope is parsed, and refused when malformed', () async {
      reply = (_) => {
        'marker': '/data/marker',
        'identity': '1b4e28ba-2fa1-41d2-883f-0016d3cca427',
        'passwordManagerSave': true,
        'keychainGroup': 'TEAM.group',
      };
      final scope = (await vault.installScope())!;
      expect(scope.marker, '/data/marker');
      expect(scope.identity, '1b4e28ba-2fa1-41d2-883f-0016d3cca427');
      expect(scope.passwordManagerSave, isTrue);
      expect(scope.keychainGroup, 'TEAM.group');
      reply = (_) => {'marker': '/data/marker'};
      await expectLater(vault.installScope(), _fails(.invalidResponse));
    });

    test('a locked device is reported', () async {
      final locked = vault.deviceLocked.first;
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('deviceLocked'),
        ),
        (_) {},
      );
      await expectLater(locked, completes);
    });
  });

  group('one vault call at a time', () {
    const channel = MethodChannel('test/device-vault-queue');
    final started = <String>[];
    late Completer<void> prompt;
    late DeviceVault vault;

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    setUp(() {
      started.clear();
      prompt = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        started.add(call.method);
        switch (call.method) {
          case 'read':
            await prompt.future;
            return 'secret';
          case 'metadata':
            throw PlatformException(code: 'unavailable');
          case 'capabilities':
            return {'available': true, 'protection': 'authenticationBound'};
          default:
            return null;
        }
      });
      vault = DeviceVault(channel: channel);
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('a status lookup during a prompt waits instead of failing '
        'the next step as busy', () async {
      final read = vault.read(_key, reason: 'Remove', purpose: 'delete');
      final status = vault.metadata(_key);
      final prepared = vault.prepareDelete(_key, reason: 'Remove');
      await vault.capabilities();
      await vault.installScope();
      await vault.cancel();
      await settle();
      // Only the prompt has reached the vault, first; the calls that go at
      // once reach it now.
      expect(started, ['read', 'capabilities', 'installScope', 'cancel']);

      prompt.complete();
      expect(await read, 'secret');
      // A failed lookup still frees the vault for the next call.
      await expectLater(status, _fails(.unavailable));
      expect(await prepared, isNull);
      expect(started, [
        'read',
        'capabilities',
        'installScope',
        'cancel',
        'metadata',
        'prepareDelete',
      ]);
    });
  });
}

Matcher _fails(DeviceVaultFailure failure) => throwsA(
  isA<DeviceVaultException>().having((e) => e.failure, 'failure', failure),
);
