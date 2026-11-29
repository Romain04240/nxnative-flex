import Foundation
import XCTest
@testable import Flex

final class IPadVerification: XCTestCase {
    @MainActor
    func testImportSignedIPAOnIPad() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["FLEX_IPAD_IMPORT"], let root = env["FLEX_IPAD_WORK"],
              let output = env["FLEX_IPAD_OUTPUT"], let deviceID = env["FLEX_IPAD_DEVICE"] else {
            throw XCTSkip("Select a local IPA and an authorized iPad for the import verification.")
        }
        let base = URL(fileURLWithPath: root)
        let paths = FlexPaths(support: base.appendingPathComponent("Support"),
                              cache: base.appendingPathComponent("Cache"))
        let session = CommandSession()
        let device = try await Builder(paths: paths).devices(session).first {
            $0.id == deviceID || $0.udid?.caseInsensitiveCompare(deviceID) == .orderedSame
        }
        let iPad = try XCTUnwrap(device, "iPad must be available in CoreDevice")
        let store = FlexStore(paths: paths)
        var options = store.options
        options.destination = output
        options.device = iPad
        options.team = env["FLEX_IPAD_TEAM"] ?? ""
        store.updateOptions(options)
        store.inspectIPA(URL(fileURLWithPath: source))
        while store.busy { try await Task.sleep(for: .milliseconds(200)) }
        let preview = try XCTUnwrap(store.ipaPreview, store.error ?? "IPA analysis failed")
        print("Import analyzed: \(preview.name) \(preview.version)")
        fflush(stdout)
        XCTAssertTrue(store.addImport(profile: nil), store.error ?? "Could not start the import")
        while store.busy { try await Task.sleep(for: .milliseconds(500)) }
        let job = try XCTUnwrap(store.configuration.jobs.last)
        XCTAssertEqual(job.state, .finished, job.detail ?? store.status)
        XCTAssertEqual(job.installed, true, job.detail ?? store.status)
        let path = try XCTUnwrap(job.artifact)
        let proof = try XCTUnwrap(job.artifactProof)
        XCTAssertEqual(proof.identifier, preview.identifier)
        if source.lowercased().hasSuffix(".ipa") {
            XCTAssertEqual(proof.sha256, preview.digest)
        }
        let installed = try await session.run("/usr/bin/xcrun", ["devicectl", "device", "info", "apps",
                                      "--device", iPad.id, "--bundle-id", proof.identifier, "--timeout", "30"])
        XCTAssertTrue(installed.contains(proof.identifier), "CoreDevice did not find the imported app")
        try path.write(to: base.appendingPathComponent("published.txt"), atomically: true, encoding: .utf8)
        print("CoreDevice found the imported app")
    }

    func testCompleteSignedExportAndInstall() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let root = env["FLEX_IPAD_WORK"], let output = env["FLEX_IPAD_OUTPUT"],
              let team = env["FLEX_IPAD_TEAM"], let iPad = env["FLEX_IPAD_DEVICE"],
              let input = env["FLEX_IPAD_GAME"], let key = env["FLEX_IPAD_KEYS"] else {
            throw XCTSkip("The local iPad verification needs an authorized device and local game files.")
        }
        let paths = FlexPaths(support: URL(fileURLWithPath: root).appendingPathComponent("Support"),
                              cache: URL(fileURLWithPath: root).appendingPathComponent("Cache"))
        let session = CommandSession()
        let vault = TestKeyVault()
        let keyID = UUID()
        try vault.insert(KeyMaterial.readFile(URL(fileURLWithPath: key)), for: keyID)
        let builder = Builder(paths: paths, vault: vault)
        let device = try await builder.devices(session).first { $0.id == iPad }
        let selected = try XCTUnwrap(device, "iPad must be visible in CoreDevice")
        let engine = try await Engine(paths: paths).install(.recommended, using: session,
            status: { print($0); fflush(stdout) }, log: { _ in })
        let revision = try XCTUnwrap(engine.active)
        var options = BuildOptions(platform: .mobile, language: .french, destination: output,
                                   team: team, device: selected, keyID: keyID)
        options.bundleIdentifier = env["FLEX_IPAD_BUNDLE_ID"]
        let game = Job(id: UUID(), name: env["FLEX_IPAD_GAME_NAME"] ?? "NXNative Flex iPad Test",
                       inputs: [input], options: options, revision: revision, state: .running)
        let result = try await builder.build(game, session: session,
            status: { print($0); fflush(stdout) }, didPublish: { artifact, _ in
                try artifact.path.write(to: URL(fileURLWithPath: root).appendingPathComponent("published.txt"),
                                        atomically: true, encoding: .utf8)
                print("Verified IPA exported"); fflush(stdout)
            }, line: { line in
                if line.contains(#""ev": "stage""#) || line.contains("[RED]") || line.contains("error:") {
                    print(line); fflush(stdout)
                }
            })
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.artifact.path))
        XCTAssertEqual(result.installed, true, result.installationError ?? "Installation not verified")
    }
}
