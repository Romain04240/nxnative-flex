import Foundation
import Security

protocol KeyVault: Sendable {
    func read(_ id: UUID) throws -> Data?
    func insert(_ data: Data, for id: UUID) throws
    func remove(_ id: UUID) throws
}

struct KeyVersion: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var legacyPath: String?
    var importedAt: Date?
    var removing: Bool?
    var selectOnImport: Bool?

    var ready: Bool { importedAt != nil && removing != true }
}

enum KeychainKeyError: LocalizedError {
    case signingRequired
    case unavailable
    case accessDenied
    case invalidSize
    case conflict
    case unexpected(OSStatus)

    var errorDescription: String? {
        switch self {
        case .signingRequired: "This build of NXNative Flex cannot access the keys in Keychain."
        case .unavailable: "Unlock Keychain and try again."
        case .accessDenied: "Keychain access was denied or cancelled."
        case .invalidSize: "Choose a non-empty prod.keys file no larger than 128 KiB."
        case .conflict: "The stored key does not match the imported file."
        case .unexpected(let status): "Keychain returned an unexpected error (\(status))."
        }
    }
}

struct KeychainKeys: KeyVault {
    static let maximumFileSize = 128 * 1024
    static let productionService = "net.romain04240.nxnativeflex.prod-keys"
    // This identifier must match the production signing entitlements across releases.
    private static let accessGroup = "H3W3XYM2NZ.net.romain04240.nxnativeflex"
    let service: String

    init(service: String = KeychainKeys.productionService) {
        self.service = service
    }

    func read(_ id: UUID) throws -> Data? {
        var query = try query(for: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw KeychainKeyError.unexpected(errSecDecode) }
        return data
    }

    func insert(_ data: Data, for id: UUID) throws {
        guard !data.isEmpty, data.count <= Self.maximumFileSize else { throw KeychainKeyError.invalidSize }
        var attributes = try query(for: id)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        attributes[kSecValueData as String] = data
        let status = SecItemAdd(attributes as CFDictionary, nil)
        // A replay can reuse the identifier after an interrupted import.
        if status != errSecDuplicateItem { try check(status) }
        guard try read(id) == data else { throw KeychainKeyError.conflict }
    }

    func remove(_ id: UUID) throws {
        let status = SecItemDelete(try query(for: id) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func query(for id: UUID) throws -> [String: Any] {
        guard Self.hasOfficialIdentity else { throw KeychainKeyError.signingRequired }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrAccessGroup as String: Self.accessGroup,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: false
        ]
    }

    static var hasOfficialIdentity: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let signedID = SecTaskCopyValueForEntitlement(task, "com.apple.application-identifier" as CFString, nil)
        return (signedID as? String) == accessGroup
    }

    private func check(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess: return
        case errSecMissingEntitlement: throw KeychainKeyError.signingRequired
        case errSecInteractionNotAllowed, errSecNotAvailable: throw KeychainKeyError.unavailable
        case errSecAuthFailed, errSecUserCanceled: throw KeychainKeyError.accessDenied
        default: throw KeychainKeyError.unexpected(status)
        }
    }
}
