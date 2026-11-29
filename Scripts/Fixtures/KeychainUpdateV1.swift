import Foundation
import Security

// Frozen reference for the first Keychain storage format. Keep it independent of Flex's current code.
@main
enum KeychainUpdateV1 {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3, let id = UUID(uuidString: args[2]) else { exit(2) }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrAccessGroup as String: "H3W3XYM2NZ.net.romain04240.nxnativeflex",
            kSecAttrService as String: "net.romain04240.nxnativeflex.prod-keys.keychain-update-test",
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: false
        ]

        switch args[1] {
        case "store":
            let payload = Data(repeating: 0x41, count: 128 * 1024)
            var attributes = query
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            attributes[kSecValueData as String] = payload
            require(SecItemAdd(attributes as CFDictionary, nil), errSecSuccess)

            var read = query
            read[kSecReturnData as String] = true
            read[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            require(SecItemCopyMatching(read as CFDictionary, &result), errSecSuccess)
            guard result as? Data == payload else { exit(1) }
            print("Version 1 stored and verified the synthetic item.")
        case "remove":
            let result = SecItemDelete(query as CFDictionary)
            if result != errSecItemNotFound { require(result, errSecSuccess) }
            require(SecItemCopyMatching(query as CFDictionary, nil), errSecItemNotFound)
            print("Version 1 confirmed cleanup of the synthetic item.")
        default:
            exit(2)
        }
    }

    private static func require(_ result: OSStatus, _ expected: OSStatus) {
        guard result == expected else {
            print("Version 1 reported Keychain status \(result).")
            exit(1)
        }
    }
}
