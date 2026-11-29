import Foundation

struct Simulator: Identifiable, Decodable {
    let udid: String
    let name: String
    let state: String
    let isAvailable: Bool
    var runtime: String?
    var id: String { udid }
}

enum Destinations {
    private struct CoreDevice: Decodable {
        struct Hardware: Decodable { let platform: String?; let reality: String?; let udid: String? }
        struct State: Decodable { let name: String? }
        struct Connection: Decodable {
            let pairingState: String?
            let state: String?
            let tunnelState: String?
            let transportType: String?
        }
        struct Properties: Decodable {
            let hardware: Hardware?
            let state: State?
            let connection: Connection?
        }
        let identifier: String
        let properties: Properties?
        let hardwareProperties: Hardware?
        let deviceProperties: State?
        let connectionProperties: Connection?

        var physical: Device? {
            let hardware = properties?.hardware ?? hardwareProperties
            let connection = properties?.connection ?? connectionProperties
            guard hardware?.platform?.lowercased() == "ios", hardware?.reality?.lowercased() == "physical",
                  connection?.pairingState == "paired",
                  let name = properties?.state?.name ?? deviceProperties?.name,
                  let udid = hardware?.udid, !udid.isEmpty else { return nil }
            let state = connection?.state ?? connection?.tunnelState
            let online: Bool? = state == "connected" ? true : (connection?.transportType == nil ? false : nil)
            return Device(id: identifier, name: name, udid: udid, online: online)
        }
    }

    static func physical(from data: Data) throws -> [Device] {
        struct Inventory: Decodable {
            struct Result: Decodable { let devices: [CoreDevice] }
            let result: Result
        }
        return try JSONDecoder().decode(Inventory.self, from: data).result.devices
            .compactMap(\.physical).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func simulators(using session: CommandSession) async throws -> [Simulator] {
        struct Inventory: Decodable { let devices: [String: [Simulator]] }
        let json = try await session.run("/usr/bin/xcrun", ["simctl", "list", "devices", "-j", "available"])
        return try JSONDecoder().decode(Inventory.self, from: Data(json.utf8)).devices.flatMap { runtime, sims in
            guard runtime.contains(".iOS-") else { return [Simulator]() }
            return sims.filter(\.isAvailable).map { simulator in
                var row = simulator
                row.runtime = runtime.components(separatedBy: ".iOS-").last.map {
                    "iOS " + $0.replacingOccurrences(of: "-", with: ".")
                }
                return row
            }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
