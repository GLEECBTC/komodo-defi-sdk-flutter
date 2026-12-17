import Foundation

/// The vault's storage names and security settings, read once from the
/// app's Info.plist when the plugin registers. Dart cannot change them, so
/// it cannot move the app's records or weaken how they are read.
///
/// - `DeviceVaultKeychainService`: the Keychain service records are stored
///   under. Changing it hides every record stored under the old one.
/// - `DeviceVaultKeychainGroup`: a Keychain access group. Setting it also
///   binds the vault to one install (see `InstallScope`).
/// - `DeviceVaultInstallMarker`: the install marker's path, relative to
///   Application Support. Required with a group.
/// - `DeviceVaultVerifyOwnerOnRead`: ask for the owner's check before every
///   read of a protected record, even where the Keychain would release it
///   without showing one.
/// - `DeviceVaultPasswordDomain`: the associated domain passwords are saved
///   for. Without it the vault never offers to save one.
/// - `DeviceVaultPasswordManagerSave`: reported with the install scope, so
///   the app knows whether to offer saving passwords.
struct DeviceVaultSettings {
  static let defaultService = "device-vault.v1"

  let service: String
  let verifyOwnerOnRead: Bool
  let passwordDomain: String?
  let install: InstallScope

  init(bundle: Bundle = .main) {
    let service = bundle.object(forInfoDictionaryKey: "DeviceVaultKeychainService") as? String
    self.service = service?.isEmpty == false ? service! : Self.defaultService
    verifyOwnerOnRead = bundle.object(forInfoDictionaryKey: "DeviceVaultVerifyOwnerOnRead") as? Bool ?? false
    let domain = bundle.object(forInfoDictionaryKey: "DeviceVaultPasswordDomain") as? String
    passwordDomain = domain?.isEmpty == false ? domain : nil
    install = InstallScope(bundle: bundle)
  }
}

/// Pinned once when the plugin registers. A changed or unavailable marker
/// never gives this engine access to another install's records. Without a
/// `DeviceVaultKeychainGroup` the vault is not bound to an install.
struct InstallScope {
  let group: String?
  private let passwordManagerSave: Bool
  private let required: Bool
  private let marker: URL?
  private let identity: Data?

  init(bundle: Bundle = .main) {
    let setting = bundle.object(forInfoDictionaryKey: "DeviceVaultKeychainGroup")
    passwordManagerSave = bundle.object(forInfoDictionaryKey: "DeviceVaultPasswordManagerSave") as? Bool ?? false
    required = setting != nil
    group = setting as? String
    let path = bundle.object(forInfoDictionaryKey: "DeviceVaultInstallMarker") as? String
    if let path, !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") {
      marker = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent(path)
    } else {
      marker = nil
    }
    identity = required ? marker.flatMap(Self.read) : nil
  }

  /// A marker is a regular file holding one lower-case UUID.
  private static func read(_ url: URL) -> Data? {
    guard let attrs = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
          attrs.isRegularFile == true, attrs.isSymbolicLink != true, attrs.fileSize == 36,
          let bytes = try? Data(contentsOf: url), bytes.count == 36,
          let text = String(data: bytes, encoding: .ascii),
          UUID(uuidString: text)?.uuidString.lowercased() == text else { return nil }
    return bytes
  }

  var allowsAccess: Bool {
    guard required else { return true }
    guard group?.isEmpty == false, let marker, let identity else { return false }
    return Self.read(marker) == identity
  }

  var descriptionForHost: [String: Any]? {
    guard required, allowsAccess, let group, let marker, let identity else { return nil }
    return [
      "passwordManagerSave": passwordManagerSave,
      "keychainGroup": group,
      "marker": marker.path,
      "identity": String(decoding: identity, as: UTF8.self),
    ]
  }
}
