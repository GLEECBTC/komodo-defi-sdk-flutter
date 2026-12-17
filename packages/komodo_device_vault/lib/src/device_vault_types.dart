/// How a stored credential is protected.
enum DeviceVaultProtection {
  /// Every read needs the device owner's check: biometrics or the screen
  /// lock.
  authenticationBound,

  /// Android 9 and 10: a read within 30 seconds of a screen-lock check needs
  /// no new one.
  recentDeviceAuthenticationBound,

  /// Readable while the device is unlocked, with no check of its own.
  osAccountProtected;

  /// Parses a protection name the platform vault sent.
  static DeviceVaultProtection parse(Object? value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () =>
        throw const DeviceVaultException(DeviceVaultFailure.invalidResponse),
  );
}

/// How the device owner proves who they are, as far as the platform tells.
enum DeviceUnlockMethod {
  /// A check the platform does not name more closely.
  device,

  /// Face ID.
  faceId,

  /// Touch ID.
  touchId,

  /// A fingerprint, on a device with no face or iris sensor.
  fingerprint,

  /// The screen lock alone: no biometrics are enrolled.
  screenLock;

  /// Parses an unlock method name the platform vault sent. Unknown or
  /// missing names read as [device].
  static DeviceUnlockMethod parse(Object? value) => values.firstWhere(
    (item) => item.name == value,
    orElse: () => device,
  );
}

/// What this device's vault can do.
class DeviceVaultCapabilities {
  /// Creates a capability report.
  const DeviceVaultCapabilities({
    required this.available,
    required this.protection,
    this.deviceAuthentication = false,
    this.unlockMethod = DeviceUnlockMethod.device,
  });

  /// Whether the vault can store credentials at all.
  final bool available;

  /// The strongest protection a new credential can get here.
  final DeviceVaultProtection protection;

  /// Whether the device has a screen lock, so a credential can require the
  /// owner's check.
  final bool deviceAuthentication;

  /// How the owner's check will ask.
  final DeviceUnlockMethod unlockMethod;
}

/// What the vault knows about one stored credential without opening it.
class DeviceVaultRecord {
  /// Creates a record description.
  const DeviceVaultRecord({
    required this.protection,
    required this.enrolled,
    this.revision = 0,
  });

  /// How the credential is protected.
  final DeviceVaultProtection protection;

  /// Whether reading it requires the device owner's check.
  final bool enrolled;

  /// The record's write count. Apple vaults report 0 for a protected record,
  /// whose metadata they cannot read without the owner's check.
  final int revision;
}

/// Why a vault call failed. No failure carries a secret, a key or a message
/// from the platform.
enum DeviceVaultFailure {
  /// The owner declined the check.
  canceled,

  /// The system dismissed the check (a call, an app switch, the device
  /// locking). The owner declined nothing.
  interrupted,

  /// The vault, the owner's check or this install cannot serve the call.
  unavailable,

  /// The record is gone, damaged, or its key was invalidated.
  invalidated,

  /// Biometrics are locked out after too many failed attempts.
  lockedOut,

  /// Another call holds the vault, or the record changed during the call.
  busy,

  /// The platform failed to store or read the record.
  storageFailed,

  /// The platform answered in a shape this client does not understand.
  invalidResponse;

  /// Maps a platform error code.
  static DeviceVaultFailure fromCode(String code) => switch (code) {
    'canceled' || 'cancelled' => canceled,
    'interrupted' => interrupted,
    'unavailable' => unavailable,
    'invalidated' => invalidated,
    'lockedOut' => lockedOut,
    'busy' => busy,
    _ => storageFailed,
  };
}

/// A failed vault call.
class DeviceVaultException implements Exception {
  /// Creates a vault failure.
  const DeviceVaultException(this.failure, {this.phase, this.status});

  /// What went wrong.
  final DeviceVaultFailure failure;

  /// The step that failed, when the vault named a known one.
  final String? phase;

  /// The platform's numeric status for that step, when it gave one.
  final int? status;

  @override
  String toString() => 'DeviceVaultException(${failure.name})';
}

/// What became of an offer to save a password to the platform's password
/// manager.
enum PasswordSaveOutcome {
  /// The password manager saved it.
  accepted,

  /// The owner declined.
  declined,

  /// The password manager answered without saying which.
  unknown,

  /// This device or app cannot save passwords there.
  unavailable,
}

/// The install this engine's vault is bound to, when the app binds it to
/// one. See the package README for the settings that turn it on.
class DeviceVaultInstallScope {
  /// Creates an install scope description.
  const DeviceVaultInstallScope({
    required this.marker,
    required this.identity,
    required this.passwordManagerSave,
    this.keychainGroup,
  });

  /// Parses the platform's description.
  static DeviceVaultInstallScope? parse(Object? value) {
    if (value is! Map) return null;
    final marker = value['marker'];
    final identity = value['identity'];
    if (marker is! String || identity is! String) {
      throw const DeviceVaultException(DeviceVaultFailure.invalidResponse);
    }
    final group = value['keychainGroup'];
    return DeviceVaultInstallScope(
      marker: marker,
      identity: identity,
      passwordManagerSave: value['passwordManagerSave'] == true,
      keychainGroup: group is String ? group : null,
    );
  }

  /// The path of the marker file this engine pinned.
  final String marker;

  /// The marker's contents when it was pinned.
  final String identity;

  /// Whether the app may offer to save passwords to the password manager.
  final bool passwordManagerSave;

  /// The Keychain access group records are stored in (Apple only).
  final String? keychainGroup;
}
