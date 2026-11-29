import Foundation
import XCTest
@testable import Flex

final class IPAImportTests: XCTestCase {
    func testDeviceInventorySeparatesHardwareAndSimulators() throws {
        let fixture = #"{"result":{"devices":[{"identifier":"device","properties":{"hardware":{"platform":"iOS","reality":"physical","udid":"local"},"state":{"name":"iPad"},"connection":{"pairingState":"paired","state":"disconnected","transportType":"localNetwork"}}},{"identifier":"simulator","hardwareProperties":{"platform":"iOS","reality":"simulated","udid":"simulated"},"deviceProperties":{"name":"iPad"},"connectionProperties":{"pairingState":"paired","tunnelState":"connected"}}]}}"#
        let devices = try Destinations.physical(from: Data(fixture.utf8))
        XCTAssertEqual(devices.map(\.id), ["device"])
        XCTAssertNil(devices.first?.online)
    }

    func testNewControlsAreLocalizedInAllSixLanguages() {
        let keys = ["Import an IPA", "Physical devices", "Detect Apple team", "Sign and install"] + AdvancedSetting.settings.map(\.label)
        for language in ["fr", "it", "es", "pt", "de"] {
            for key in keys where key != "HDR" && key != "Microphone" && key != "Rotation" {
                XCTAssertNotEqual(Copy.text(key, language: language), key, "\(language): \(key)")
            }
        }
        XCTAssertEqual(Set(GameLanguage.allCases.map(\.rawValue)), ["fr", "en-US", "it", "es", "pt", "de"])
    }

    func testOrdinaryIPAAndCaseCollision() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("flex-ipa-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = CommandSession()
        let builder = Builder(paths: FlexPaths(support: root, cache: root))
        let python = try await Engine(paths: builder.paths).systemPython(session)
        let makeIPA = #"""
import plistlib, zipfile, sys
with zipfile.ZipFile(sys.argv[1], "w") as ipa:
    base = "Payload/Demo.app/"
    ipa.writestr(base + "Info.plist", plistlib.dumps({"CFBundleExecutable": "Demo", "CFBundleIdentifier": "org.example.demo"}))
    ipa.writestr(base + "Demo", "synthetic")
    ipa.writestr("SwiftSupport/metadata", "synthetic")
    if sys.argv[2] == "collision":
        ipa.writestr(base + "demo", "collision")
"""#
        let input = root.appendingPathComponent("fixture.ipa")
        _ = try await session.run(python, ["-c", makeIPA, input.path, "valid"])
        let result = try await builder.readIPA(input, root: root, mode: "import", python: python, using: session)
        XCTAssertEqual(result.identifier, "org.example.demo")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Payload/Demo.app/Demo").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("SwiftSupport").path))

        _ = try await session.run(python, ["-c", makeIPA, input.path, "collision"])
        do {
            _ = try await builder.readIPA(input, root: root, mode: "inspect", python: python, using: session)
            XCTFail("Expected case collision to be rejected")
        } catch {
            XCTAssertEqual(error.localizedDescription, "The IPA has conflicting or unsupported paths.")
        }
    }

    func testRejectsInvalidCatalogAndExcessiveDepth() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-ZIP-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = FlexPaths(support: root, cache: root)
        let builder = Builder(paths: paths)
        let session = CommandSession()
        let python = try await Engine(paths: paths).systemPython(session)
        let input = root.appendingPathComponent("Preview.ipa")
        let fixture = #"""
import pathlib
import plistlib
import struct
import sys
import zipfile
path, case = sys.argv[1:]
prefix = "Payload/Demo.app/"
with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as ipa:
    ipa.writestr(prefix + "Info.plist", plistlib.dumps({"CFBundleExecutable": "Demo", "CFBundleIdentifier": "org.example.demo"}))
    ipa.writestr(prefix + "Demo", "demo")
    if case == "depth":
        ipa.writestr(prefix + "nested/" * 33 + "Asset", "demo")
if case == "count":
    file = pathlib.Path(path)
    data = bytearray(file.read_bytes())
    struct.pack_into("<HH", data, len(data) - 22 + 8, 1, 1)
    file.write_bytes(data)
"""#
        for (variant, message) in [("count", "The IPA catalog has an invalid entry count."),
                                   ("depth", "The IPA has conflicting or unsupported paths.")] {
            _ = try await session.run(python, ["-c", fixture, input.path, variant])
            do {
                _ = try await builder.readIPA(input, root: root, mode: "inspectDigest", python: python, using: session)
                XCTFail("Expected invalid ZIP to be rejected")
            } catch {
                XCTAssertEqual(error.localizedDescription, message)
            }
        }
    }

    func testReadsLongCommentsInStandardAndZIP64Archives() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-ZIP-Comment-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = FlexPaths(support: root, cache: root)
        let builder = Builder(paths: paths)
        let session = CommandSession()
        let python = try await Engine(paths: paths).systemPython(session)
        let fixture = #"""
import plistlib
import sys
import zipfile
path, variant = sys.argv[1:3]
if variant == "ZIP64":
    zipfile.ZIP64_LIMIT = 100
with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as ipa:
    ipa.writestr("Payload/Demo.app/Info.plist",
        plistlib.dumps({"CFBundleExecutable": "Demo", "CFBundleIdentifier": "org.example.demo"}))
    ipa.writestr("Payload/Demo.app/Demo", "demo")
with open(path, "rb") as data:
    end = zipfile._EndRecData(data)
    footer = 0 if variant != "ZIP64" else zipfile.sizeEndCentDir64 + zipfile.sizeEndCentDir64Locator
    length = zipfile.ZIP_MAX_COMMENT - end[zipfile._ECD_SIZE] - footer + int(sys.argv[3])
with zipfile.ZipFile(path, "a") as ipa:
    ipa.comment = b"x" * length
"""#
        for variant in ["ZIP", "ZIP64"] {
            for adjustment in ["0", "1"] {
                let input = root.appendingPathComponent("\(variant)-\(adjustment).ipa")
                _ = try await session.run(python, ["-c", fixture, input.path, variant, adjustment])
                let metadata = try await builder.readIPA(input, root: root, mode: "inspectDigest", python: python, using: session)
                XCTAssertEqual(metadata.identifier, "org.example.demo")
                XCTAssertNotNil(metadata.digest)
            }
        }
    }

    func testRecognizesCurrentAndLegacyDeviceBinaries() {
        XCTAssertTrue(MobileExport.isIOSDeviceBuild("cmd LC_BUILD_VERSION\n platform IOS"))
        XCTAssertTrue(MobileExport.isIOSDeviceBuild("cmd LC_VERSION_MIN_IPHONEOS\n version 10.0"))
        XCTAssertFalse(MobileExport.isIOSDeviceBuild("cmd LC_BUILD_VERSION\n platform IOSSIMULATOR"))
        XCTAssertFalse(MobileExport.isIOSDeviceBuild("cmd LC_VERSION_MIN_MACOSX"))
    }

    func testXcodeArchiveFingerprintIncludesResources() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("Example.xcarchive")
        let app = archive.appendingPathComponent("Products/Applications/Example.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "org.example.test"],
            format: .xml, options: 0).write(to: app.appendingPathComponent("Info.plist"))
        let resource = app.appendingPathComponent("Resource")
        try Data([1]).write(to: resource)
        let builder = Builder(paths: FlexPaths(support: root, cache: root))
        let session = CommandSession()
        let first = try await builder.inspectImport(archive, using: session)
        try Data([2]).write(to: resource)
        let second = try await builder.inspectImport(archive, using: session)
        XCTAssertEqual(first.identifier, second.identifier)
        XCTAssertNotNil(first.digest)
        XCTAssertNotEqual(first.digest, second.digest)
    }

    func testLocalAppleIdentityWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment["FLEX_VERIFY_KEYCHAIN"] == "1" else {
            throw XCTSkip("Local signing identity check was not requested.")
        }
        let identities = try await AppleIdentity.available(using: CommandSession())
        XCTAssertFalse(identities.isEmpty)
        XCTAssertTrue(identities.allSatisfy { $0.team.count == 10 })
    }

    func testExistingSignedIPAWithoutInstalling() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let ipa = env["FLEX_VERIFY_IPA"], let folder = env["FLEX_VERIFY_WORK"] else {
            throw XCTSkip("No local signed IPA was selected for verification.")
        }
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = CommandSession()
        let paths = FlexPaths(support: root, cache: root)
        let python = try await Engine(paths: paths).systemPython(session)
        let metadata = try await Builder(paths: paths).readIPA(URL(fileURLWithPath: ipa),
                            root: root, mode: "import", python: python, using: session)
        XCTAssertTrue(metadata.hasProfile)
        let app = root.appendingPathComponent("Payload").appendingPathComponent(metadata.bundle)
        try await MobileExport.requireDeviceBinary(app, using: session)
        try await MobileExport.verifyApp(app, root: root, team: "", udid: nil,
                            expectedIdentifier: metadata.identifier, using: session, line: { _ in })

        if env["FLEX_VERIFY_RESIGN"] == "1" {
            let profile = root.appendingPathComponent("test.mobileprovision")
            try FileManager.default.copyItem(at: app.appendingPathComponent("embedded.mobileprovision"), to: profile)
            let data = try MobileExport.profileData(profile)
            let decodedProfile = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            let team = try XCTUnwrap((decodedProfile?["TeamIdentifier"] as? [String])?.first)
            try await MobileExport.resign(app, identifier: metadata.identifier, profile: profile,
                                         root: root, team: team, udid: nil, using: session, line: { _ in })
            try await MobileExport.verifyApp(app, root: root, team: team, udid: nil,
                                             expectedIdentifier: metadata.identifier, using: session, line: { _ in })
        }
    }
}
