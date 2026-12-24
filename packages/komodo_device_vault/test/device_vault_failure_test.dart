import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_device_vault/komodo_device_vault.dart';
import 'package:logging/logging.dart';

const _key = 'immutable-entry.credential';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('platform error codes', () {
    test('a dismissed prompt stays distinct from a declined one', () {
      expect(
        DeviceVaultFailure.fromCode('interrupted'),
        DeviceVaultFailure.interrupted,
      );
      expect(
        DeviceVaultFailure.fromCode('canceled'),
        DeviceVaultFailure.canceled,
      );
      expect(
        DeviceVaultFailure.fromCode('cancelled'),
        DeviceVaultFailure.canceled,
      );
    });

    test('the remaining codes keep their closed mapping', () {
      const expected = {
        'unavailable': DeviceVaultFailure.unavailable,
        'invalidated': DeviceVaultFailure.invalidated,
        'lockedOut': DeviceVaultFailure.lockedOut,
        'busy': DeviceVaultFailure.busy,
        'storageFailed': DeviceVaultFailure.storageFailed,
        'anything-else': DeviceVaultFailure.storageFailed,
      };
      for (final MapEntry(key: code, value: failure) in expected.entries) {
        expect(DeviceVaultFailure.fromCode(code), failure, reason: code);
      }
    });
  });

  group('vault failure diagnostics', () {
    String line(String method, PlatformException error) =>
        deviceVaultDiagnostic(method, deviceVaultFailure(error));

    test('keep only a known step and a numeric status', () {
      expect(
        line(
          'metadata',
          PlatformException(
            code: 'unavailable',
            message: 'free text the vault must never be trusted with',
            details: {'phase': 'attributes', 'status': -25308, 'key': _key},
          ),
        ),
        'Vault operation=metadata result=unavailable '
        'phase=attributes status=-25308',
      );
    });

    test('drop unknown steps, text statuses and loose details', () {
      expect(
        line(
          'read',
          PlatformException(
            code: 'storageFailed',
            details: {'phase': 'mnemonic', 'status': '-1'},
          ),
        ),
        'Vault operation=read result=storageFailed',
      );
      expect(
        line(
          'read',
          PlatformException(
            code: 'interrupted',
            details: {'phase': 'verifyWrite'},
          ),
        ),
        'Vault operation=read result=interrupted phase=verifyWrite',
      );
      expect(
        line('write', PlatformException(code: 'canceled', details: 'raw text')),
        'Vault operation=write result=canceled',
      );
      expect(
        line(
          'read',
          PlatformException(
            code: 'storageFailed',
            details: {'phase': 'read', 'status': 1 << 40},
          ),
        ),
        'Vault operation=read result=storageFailed phase=read',
      );
    });

    test('the exception names only its failure', () {
      final failure = deviceVaultFailure(
        PlatformException(
          code: 'unavailable',
          message: 'secret',
          details: {'phase': 'attributes', 'status': -25308},
        ),
      );
      expect(failure.toString(), 'DeviceVaultException(unavailable)');
      expect(failure.phase, 'attributes');
      expect(failure.status, -25308);
    });

    test('a failed vault call logs that line and nothing else', () async {
      const channel = MethodChannel('test/device-vault-diagnostics');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async {
              throw PlatformException(
                code: 'unavailable',
                message: 'do not log this',
                details: {'phase': 'attributes', 'status': -25308},
              );
            });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);

      await expectLater(
        DeviceVault(channel: channel).metadata(_key),
        throwsA(
          isA<DeviceVaultException>()
              .having(
                (e) => e.failure,
                'failure',
                DeviceVaultFailure.unavailable,
              )
              .having((e) => e.status, 'status', -25308),
        ),
      );

      final logged = [
        for (final record in records)
          if (record.loggerName == 'DeviceVault') record,
      ];
      const expected =
          'Vault operation=metadata result=unavailable '
          'phase=attributes status=-25308';
      expect(logged.map((record) => record.message), [expected]);
      expect(logged.single.level, Level.WARNING);
      expect(logged.single.error, isNull);
    });

    test('a missing plugin reads as unavailable', () async {
      const channel = MethodChannel('test/device-vault-missing');
      await expectLater(
        DeviceVault(channel: channel).capabilities(),
        throwsA(
          isA<DeviceVaultException>().having(
            (e) => e.failure,
            'failure',
            DeviceVaultFailure.unavailable,
          ),
        ),
      );
    });
  });
}
