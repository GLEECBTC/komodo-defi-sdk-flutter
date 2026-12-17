# komodo_device_vault

Device-bound credential storage for Flutter apps on iOS, macOS and Android.
A record written with `requireAuthentication: true` can only be read after the
device owner's check (Face ID, Touch ID, fingerprint, or the device passcode).
The operating system enforces that check: the vault never stores a secret
behind a Boolean flag.

- **iOS and macOS:** a Keychain generic-password item with `.userPresence`
  access control, kept on this device only (`ThisDeviceOnly`) and never
  synchronised. macOS uses the data-protection keychain, which needs a signed
  app with a Keychain access group entitlement.
- **Android:** AES-GCM keys in the Android Keystore that require user
  authentication, used through `BiometricPrompt` or the device credential
  screen. The app's activity must be a `FlutterFragmentActivity`.

Other platforms answer every call as `DeviceVaultFailure.unavailable`.

## Use

```dart
final vault = DeviceVault(
  prompts: const DeviceVaultPrompts(
    unlock: 'Unlock your account',
    protect: 'Protect your account',
  ),
);

await vault.write('account', secret, requireAuthentication: true);
final value = await vault.read(
  'account',
  reason: 'Unlock your account',
  requireAuthentication: true,
);
```

Calls reach the platform one at a time, so a status lookup made while a
prompt is showing waits for it instead of failing as `busy`. `cancel`,
`capabilities` and `installScope` go at once.

After a protected `write`, call `read` with `purpose: 'verifyWrite'` within
30 seconds to confirm the record without a second prompt on Apple platforms.

`capabilities()` reports the unlock method the device will offer
(`faceId`, `touchId`, `fingerprint`, `device`, or `screenLock` when no strong
biometric is available), so an app can label its unlock button.

`deviceLocked` emits when the device locks; any check in progress ends with
`interrupted`.

Failures arrive as `DeviceVaultException`. Its `toString()` names only the
failure. `deviceVaultDiagnostic()` gives a log line holding only the method,
the failure, a known phase and a numeric platform status.

## Configuration

Storage names and security settings come from the app's native
configuration, so Dart code cannot move or weaken the app's records.
Changing a storage name hides every record stored under the old one.

### Info.plist (iOS and macOS)

| Key | Type | Default | Meaning |
|---|---|---|---|
| `DeviceVaultKeychainService` | String | `device-vault.v1` | Keychain service the records use. |
| `DeviceVaultKeychainGroup` | String | none | Keychain access group. Setting it also binds the vault to one install (below). |
| `DeviceVaultInstallMarker` | String | none | Install marker path, relative to Application Support. Required with a group. |
| `DeviceVaultVerifyOwnerOnRead` | Boolean | `false` | Ask for the owner's check before every read of a protected record, even where the Keychain would release it silently. |
| `DeviceVaultPasswordDomain` | String | none | Associated domain for `savePassword` (iOS). Without it `savePassword` answers `unavailable`. |
| `DeviceVaultPasswordManagerSave` | Boolean | `false` | Reported by `installScope()`. |

### Android manifest `<meta-data>`

| Name | Default | Meaning |
|---|---|---|
| `com.komodo.devicevault.PREFERENCES` | `device_vault_v1` | Shared-preferences file holding the sealed records. |
| `com.komodo.devicevault.KEY_PREFIX` | `device_vault.v1.` | Prefix of every Keystore alias the vault creates. |
| `com.komodo.devicevault.REQUIRE_INSTALL_MARKER` | `false` | Bind the vault to one install (below). |
| `com.komodo.devicevault.INSTALL_MARKER` | none | Marker file name in the app's no-backup directory. |

### Install scope

An app that shares its records with another process, such as an app
extension, can bind the vault to one install. The host writes a marker file
holding a lower-case UUID before the plugin registers. The vault pins that
value at start-up and refuses every call once the marker changes or
disappears, so a reinstalled or restored copy never reaches another
install's records. `installScope()` returns the pinned marker, or `null` when
the vault is not bound to an install or the marker no longer matches.

## Testing

`flutter test` covers the Dart client. The native vaults need a signed build
on a physical device: the iOS Simulator stores Keychain access control but
never enforces it. Simulator builds apply the owner check themselves so the
flow can be exercised, but that does not prove device behaviour.
