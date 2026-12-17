import 'dart:async';

import 'package:flutter/services.dart';
import 'package:komodo_device_vault/src/device_vault_diagnostics.dart';
import 'package:komodo_device_vault/src/device_vault_prompts.dart';
import 'package:komodo_device_vault/src/device_vault_types.dart';
import 'package:logging/logging.dart';

/// Credentials stored on this device behind the owner's check: the Keychain
/// on iOS and macOS, the Android Keystore on Android.
///
/// The platform enforces a stored record's protection. Passing
/// `requireAuthentication: false` never reads a protected record without
/// the owner's check, and never weakens one.
///
/// Calls reach the platform one at a time, in the order they were made.
/// [cancel], [capabilities] and [installScope] go at once.
class DeviceVault {
  /// Creates a client for the platform vault.
  DeviceVault({
    this.prompts = const DeviceVaultPrompts(),
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'deviceLocked') _deviceLocked.add(null);
    });
  }

  /// The platform channel the plugin serves.
  static const channelName = 'komodo_device_vault';

  /// The words the owner's check shows.
  final DeviceVaultPrompts prompts;

  final MethodChannel _channel;
  final _deviceLocked = StreamController<void>.broadcast();
  static final _log = Logger('DeviceVault');

  /// The vault serves one call at a time and refuses another as busy.
  /// Status lookups made while a prompt is showing would take the slot the
  /// operation's next step needs, so calls wait their turn here instead.
  Future<void>? _lastInLine;

  /// Fires when the device locks. The platform has already ended any check
  /// that was showing, as [DeviceVaultFailure.interrupted].
  Stream<void> get deviceLocked => _deviceLocked.stream;

  /// What this device's vault can do.
  Future<DeviceVaultCapabilities> capabilities() async {
    final result = await _invoke<Map<Object?, Object?>>('capabilities');
    if (result == null) {
      throw const DeviceVaultException(DeviceVaultFailure.invalidResponse);
    }
    return DeviceVaultCapabilities(
      available: result['available'] == true,
      protection: DeviceVaultProtection.parse(result['protection']),
      deviceAuthentication: result['deviceAuthentication'] == true,
      unlockMethod: DeviceUnlockMethod.parse(result['unlockMethod']),
    );
  }

  /// Describes the record stored under [key], or null when there is none,
  /// without showing the owner's check.
  Future<DeviceVaultRecord?> metadata(String key) async {
    final result = await _invoke<Map<Object?, Object?>>(
      'metadata',
      arguments: {'key': key},
    );
    if (result == null) return null;
    return DeviceVaultRecord(
      protection: DeviceVaultProtection.parse(result['protection']),
      enrolled: result['enrolled'] == true,
      revision: (result['revision'] as num?)?.toInt() ?? 0,
    );
  }

  /// Stores [value] under [key]. With [requireAuthentication], the owner's
  /// check protects it, and the write itself asks for that check, showing
  /// [reason] or [DeviceVaultPrompts.protect]. Replacing a protected record
  /// asks for its check first.
  ///
  /// On Apple devices a protected write leaves a one-use grant for 30
  /// seconds: confirm it by reading [key] back with purpose `verifyWrite`,
  /// which reuses the write's check instead of asking again.
  Future<void> write(
    String key,
    String value, {
    required bool requireAuthentication,
    String? reason,
  }) => _invoke<void>(
    'write',
    arguments: {
      'key': key,
      'value': value,
      'requireAuthentication': requireAuthentication,
      'reason': ?reason,
    },
  );

  /// Reads the value stored under [key], or null when there is none. A
  /// protected record asks for the owner's check, showing [reason].
  ///
  /// [purpose] `verifyWrite` confirms a protected write (see [write]).
  /// Purpose `delete` lets a [prepareDelete] that follows within 60 seconds
  /// reuse this check. Other purposes are passed on and ignored.
  Future<String?> read(
    String key, {
    required String reason,
    bool requireAuthentication = false,
    String? purpose,
  }) => _invoke<String>(
    'read',
    arguments: {
      'key': key,
      'reason': reason,
      'requireAuthentication': requireAuthentication,
      'purpose': ?purpose,
    },
  );

  /// Authorizes one deletion of the record now stored under [key] and
  /// returns its token. The token expires after 60 seconds and works only
  /// while the same record is stored.
  Future<String?> prepareDelete(String key, {required String reason}) =>
      _invoke<String>(
        'prepareDelete',
        arguments: {'key': key, 'reason': reason},
      );

  /// Deletes the record stored under [key]. Without an [authorization] from
  /// [prepareDelete], a protected record asks for the owner's check first.
  Future<void> delete(String key, {String? authorization}) => _invoke<void>(
    'delete',
    arguments: {'key': key, 'authorization': ?authorization},
  );

  /// Ends the check or call in progress, as [DeviceVaultFailure.canceled].
  Future<void> cancel() => _invoke<void>('cancel');

  /// Android only: replaces a record whose keys the platform has proven
  /// unusable (for example after new biometrics were enrolled). Call it
  /// only after verifying [value] some other way. Always protected.
  Future<void> repairInvalidated(String key, String value) => _invoke<void>(
    'repairInvalidated',
    arguments: {'key': key, 'value': value, 'requireAuthentication': true},
  );

  /// Offers to save a password to the platform's password manager.
  Future<PasswordSaveOutcome> savePassword({
    required String username,
    required String password,
    required String title,
  }) async {
    final result = await _invoke<String>(
      'savePassword',
      arguments: {'username': username, 'password': password, 'title': title},
    );
    return PasswordSaveOutcome.values.firstWhere(
      (item) => item.name == result,
      orElse: () => PasswordSaveOutcome.unknown,
    );
  }

  /// The install this engine is bound to, or null when the app binds none.
  Future<DeviceVaultInstallScope?> installScope() async =>
      DeviceVaultInstallScope.parse(await _invoke<Object>('installScope'));

  Future<T?> _invoke<T>(String method, {Map<String, Object?>? arguments}) {
    Future<T?> send() => _call<T>(method, arguments: arguments);
    if (method == 'cancel' ||
        method == 'capabilities' ||
        method == 'installScope') {
      return send();
    }
    final ahead = _lastInLine;
    // With nothing in flight the call leaves now, before any later cancel.
    final call = ahead == null ? send() : ahead.then((_) => send());
    final settled = call.then<void>((_) {}, onError: (Object _) {});
    _lastInLine = settled;
    unawaited(
      settled.whenComplete(() {
        if (identical(_lastInLine, settled)) _lastInLine = null;
      }),
    );
    return call;
  }

  Future<T?> _call<T>(String method, {Map<String, Object?>? arguments}) async {
    try {
      return await _channel.invokeMethod<T>(
        method,
        arguments == null ? null : {...arguments, 'prompts': prompts.toMap()},
      );
    } on MissingPluginException {
      throw const DeviceVaultException(DeviceVaultFailure.unavailable);
    } on PlatformException catch (error) {
      final failure = deviceVaultFailure(error);
      _log.warning(deviceVaultDiagnostic(method, failure));
      throw failure;
    }
  }
}
