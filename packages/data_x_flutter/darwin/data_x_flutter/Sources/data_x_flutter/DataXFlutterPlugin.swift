import Foundation
import Security

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// Platform side of data_x_flutter: directories, Keychain key storage, backup
/// exclusion and file protection. The engine itself is loaded through Dart
/// native assets, not through this plugin.
public class DataXFlutterPlugin: NSObject, FlutterPlugin, DataXHostApi {
  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    DataXHostApiSetup.setUp(binaryMessenger: messenger, api: DataXFlutterPlugin())
  }

  // MARK: Directories

  func directories() throws -> PlatformDirectories {
    let fm = FileManager.default
    var support = try fm.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    #if os(macOS)
      // Outside the sandbox Application Support is shared by every app.
      if let id = Bundle.main.bundleIdentifier {
        support.appendPathComponent(id, isDirectory: true)
      }
    #endif
    var noBackup = support.appendingPathComponent("NoBackup", isDirectory: true)
    try fm.createDirectory(at: noBackup, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try noBackup.setResourceValues(values)
    return PlatformDirectories(support: support.path, noBackup: noBackup.path)
  }

  // MARK: Keychain

  private static let service = "dev.haccoo.datax.keys"
  /// Service name up to 0.1.3. Never remove: its keys open existing databases.
  private static let legacyService = "dev.datax.keys"
  #if os(macOS)
    /// The data protection keychain needs a signed app with a team; ad-hoc
    /// debug builds fall back to the login keychain.
    private static var useDataProtectionKeychain = true
  #endif

  private func query(_ alias: String, _ service: String) -> [String: Any] {
    var q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: alias,
    ]
    #if os(macOS)
      if Self.useDataProtectionKeychain {
        q[kSecUseDataProtectionKeychain as String] = true
      }
    #endif
    return q
  }

  /// Runs a Keychain call, retrying once without the data protection keychain
  /// when the app lacks the entitlement for it (macOS only).
  private func keychain(_ body: () -> OSStatus) -> OSStatus {
    let status = body()
    #if os(macOS)
      if status == errSecMissingEntitlement && Self.useDataProtectionKeychain {
        Self.useDataProtectionKeychain = false
        return body()
      }
    #endif
    return status
  }

  private func failure(_ status: OSStatus, _ what: String) -> PigeonError {
    let text = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
    return PigeonError(code: "keychain", message: "\(what): \(text)", details: Int(status))
  }

  func readKey(alias: String) throws -> FlutterStandardTypedData? {
    try readKey(alias, Self.service) ?? readKey(alias, Self.legacyService)
  }

  private func readKey(_ alias: String, _ service: String) throws -> FlutterStandardTypedData? {
    var result: AnyObject?
    let status = keychain {
      var q = query(alias, service)
      q[kSecReturnData as String] = true
      q[kSecMatchLimit as String] = kSecMatchLimitOne
      return SecItemCopyMatching(q as CFDictionary, &result)
    }
    switch status {
    case errSecSuccess:
      guard let data = result as? Data else { return nil }
      return FlutterStandardTypedData(bytes: data)
    case errSecItemNotFound:
      return nil
    default:
      throw failure(status, "reading key \(alias)")
    }
  }

  func writeKey(alias: String, key: FlutterStandardTypedData) throws {
    try deleteKey(alias: alias)
    let status = keychain {
      var q = query(alias, Self.service)
      q[kSecValueData as String] = key.data
      // Readable in the background after the first unlock; never migrated to
      // another device (databases using it live in the no-backup directory).
      q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      return SecItemAdd(q as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw failure(status, "storing key \(alias)") }
  }

  func deleteKey(alias: String) throws {
    for service in [Self.service, Self.legacyService] {
      let status = keychain { SecItemDelete(query(alias, service) as CFDictionary) }
      guard status == errSecSuccess || status == errSecItemNotFound else {
        throw failure(status, "deleting key \(alias)")
      }
    }
  }

  // MARK: Files

  func excludeFromBackup(path: String) throws -> Bool {
    var url = URL(fileURLWithPath: path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
    return true
  }

  func setFileProtection(path: String, protection: FileProtection) throws -> Bool {
    #if os(iOS)
      let type: FileProtectionType =
        switch protection {
        case .none: .none
        case .complete: .complete
        case .completeUnlessOpen: .completeUnlessOpen
        case .completeUntilFirstUserAuthentication: .completeUntilFirstUserAuthentication
        }
      try FileManager.default.setAttributes([.protectionKey: type], ofItemAtPath: path)
      return true
    #else
      return false
    #endif
  }
}
