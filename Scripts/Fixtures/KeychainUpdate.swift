import Foundation

@main
enum KeychainUpdate {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3, let id = UUID(uuidString: args[2]) else { exit(2) }

        let store = KeychainKeys(service: KeychainKeys().service + ".keychain-update-test")
        let payload = Data(repeating: 0x41, count: 128 * 1024)

        switch args[1] {
        case "read":
            guard let stored = try store.read(id) else {
                print("Version 2 could not find the synthetic item.")
                exit(1)
            }
            guard stored == payload else {
                print("Version 2 recovered different data.")
                exit(1)
            }
            print("Version 2 recovered the same synthetic item.")
        case "remove":
            try store.remove(id)
            guard try store.read(id) == nil else { exit(1) }
            print("The synthetic item was removed.")
        default:
            exit(2)
        }
    }
}
