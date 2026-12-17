import 'package:flutter/services.dart';
import 'package:komodo_device_vault/src/device_vault_types.dart';

/// Steps the platform vaults name in a failure's details.
const deviceVaultPhases = {
  'preflight',
  'authorize',
  'accessControl',
  'attributes',
  'read',
  'add',
  'update',
  'commit',
  'verifyWrite',
  'delete',
  'confirm',
};

/// The failure a platform error stands for, with only a known step and a
/// numeric status kept from its details.
DeviceVaultException deviceVaultFailure(PlatformException error) {
  final details = error.details;
  final phase = details is Map ? details['phase'] : null;
  final status = details is Map ? details['status'] : null;
  return DeviceVaultException(
    DeviceVaultFailure.fromCode(error.code),
    phase: phase is String && deviceVaultPhases.contains(phase) ? phase : null,
    status: status is int && status.abs() < 1000000 ? status : null,
  );
}

/// One diagnostic line for a failed vault call: the method, the failure,
/// and only a known step and a numeric platform status. Messages, arguments
/// and keys never leave the channel.
String deviceVaultDiagnostic(String method, DeviceVaultException failure) =>
    'Vault operation=$method result=${failure.failure.name}'
    '${failure.phase == null ? '' : ' phase=${failure.phase}'}'
    '${failure.status == null ? '' : ' status=${failure.status}'}';
