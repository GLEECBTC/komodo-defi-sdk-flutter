/// Credentials stored on the device behind the owner's biometrics or screen
/// lock.
library;

export 'src/device_vault.dart';
export 'src/device_vault_diagnostics.dart'
    show deviceVaultDiagnostic, deviceVaultFailure;
export 'src/device_vault_prompts.dart';
export 'src/device_vault_types.dart';
