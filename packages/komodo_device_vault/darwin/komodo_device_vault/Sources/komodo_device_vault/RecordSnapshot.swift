import Foundation
import LocalAuthentication
import Security

/// Identity of a single credential revision. Every write changes the record
/// ID inside metadata, including updates that keep the persistent ref.
struct RecordSnapshot: Equatable {
  let metadata: Data
  let persistentReference: Data?

  func readQuery(scoped: [String: Any], context: LAContext) -> [String: Any] {
    // A list of persistent references is a macOS search convention. Match
    // the vault's own service, account, group and exact record metadata,
    // and ask for the ref with the bytes so a replacement cannot win a race.
    var request = scoped
    request[kSecAttrGeneric as String] = metadata
    request[kSecReturnAttributes as String] = true
    request[kSecReturnPersistentRef as String] = true
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    request[kSecUseAuthenticationContext as String] = context
    return request
  }

  /// The record's bytes, only when they arrived with this exact revision.
  func verifiedData(_ result: CFTypeRef?) -> Data? {
    guard let attributes = result as? [String: Any],
          attributes[kSecAttrGeneric as String] as? Data == metadata,
          attributes[kSecValuePersistentRef as String] as? Data == persistentReference else { return nil }
    return attributes[kSecValueData as String] as? Data
  }
}
