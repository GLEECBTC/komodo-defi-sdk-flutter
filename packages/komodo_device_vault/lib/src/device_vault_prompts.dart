/// The words the platform shows when it asks for the device owner's check.
///
/// Storage names and security settings are not here: an app sets those in
/// its Info.plist and Android manifest, so Dart cannot change where its
/// records live or weaken how they are read. The package README lists them.
class DeviceVaultPrompts {
  /// Creates prompt text. The defaults name no app.
  const DeviceVaultPrompts({
    this.unlock = 'Confirm it is you',
    this.protect = 'Protect this credential with your device lock',
    this.enableBiometrics = 'Enable fingerprint unlock',
    this.screenLockDescription = 'Use your screen lock to continue',
    this.usePin = 'Use device PIN',
  });

  /// Shown when a call gives no reason of its own.
  final String unlock;

  /// Shown when a credential is first protected with the owner's check.
  final String protect;

  /// Android 9 and 10: the title of the extra fingerprint prompt that adds
  /// biometric unlock after the screen-lock check.
  final String enableBiometrics;

  /// Android 9 and 10: the description on the screen-lock check.
  final String screenLockDescription;

  /// Android 9 and 10: the fingerprint prompt's button that falls back to
  /// the screen lock.
  final String usePin;

  /// The form the platform vault reads.
  Map<String, String> toMap() => {
    'unlock': unlock,
    'protect': protect,
    'enableBiometrics': enableBiometrics,
    'screenLockDescription': screenLockDescription,
    'usePin': usePin,
  };
}
