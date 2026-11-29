import Foundation
import XCTest
@testable import Flex

final class FlexTests: XCTestCase {
    func testConfigurationKeepsPinnedRevisionAndProfile() throws {
        let options = BuildOptions(platform: .mobile, language: .french, destination: "/somewhere",
                                   key: "/keys/prod.keys", team: "ABC123DE45",
                                   showFPS: false, motion: true, renderScale: 0.9, device: nil)
        let revision = Revision.recommended
        var configuration = Configuration()
        configuration.profiles = [Profile(name: "iPad", options: options)]
        configuration.jobs = [Job(id: UUID(), name: "Game", inputs: ["/sources/Game.nsp"], options: options,
                                  revision: revision, state: .waiting)]

        let decoded = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(configuration))
        XCTAssertEqual(decoded.jobs.first?.revision, revision)
        XCTAssertEqual(decoded.jobs.first?.options, options)
        XCTAssertEqual(decoded.profiles.first?.options, options)
    }

    func testUpstreamProgressKeepsUnknownFractionAndCount() throws {
        let stage = Data(#"{"ev":"stage","k":2,"n":9,"name":"extract","step":"reading"}"#.utf8)
        let progress = try JSONDecoder().decode(BuildProgress.self, from: stage)
        XCTAssertEqual(progress.k, 2)
        XCTAssertEqual(progress.n, 9)
        XCTAssertNil(progress.frac)
    }

    func testCommandReadsOutputAndReportsFailure() async throws {
        let session = CommandSession()
        let output = try await session.run("/usr/bin/printf", ["%s", "file with spaces"])
        XCTAssertEqual(output, "file with spaces")
        do {
            _ = try await session.run("/usr/bin/false", [])
            XCTFail("Expected failure")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("false (1)"))
        }
    }

    func testCancelledCommandDoesNotStart() async throws {
        let session = CommandSession()
        session.cancel()
        do {
            _ = try await session.run("/usr/bin/true", [])
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        } catch {
            XCTFail(error.localizedDescription)
        }
    }

    func testGameFolderExcludesOldBuildProducts() throws {
        let manager = FileManager.default
        let parent = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let previousBuild = parent.appendingPathComponent("0100000000000000-work")
        try manager.createDirectory(at: previousBuild, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: parent) }
        try Data().write(to: parent.appendingPathComponent("Game.NSP"))
        try Data().write(to: parent.appendingPathComponent("Old.ipa"))
        try Data().write(to: parent.appendingPathComponent("._Game.NSP"))
        let sources = try Builder.sourceURLs([parent.path])
        XCTAssertEqual(sources.map(\.lastPathComponent), ["Game.NSP"])

        var options = BuildOptions()
        options.platform = .mac
        options.destination = parent.path
        XCTAssertThrowsError(try Builder.validate(inputs: [parent.path], options: options))
    }

    func testOfficialEngineInstall() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let smokePath = env["FLEX_SMOKE_ENGINE_DIR"] else {
            throw XCTSkip("Set FLEX_SMOKE_ENGINE_DIR to check the official repository and Python environment.")
        }
        let root = URL(fileURLWithPath: smokePath, isDirectory: true)
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let engine = Engine(paths: paths)
        let session = CommandSession()
        let revisions = try await engine.recent(session)
        XCTAssertFalse(revisions.isEmpty)
        let selected = try await engine.install(.recommended, using: session, status: { print($0) }, log: { print($0) })
        XCTAssertEqual(selected.active?.sha, Revision.recommended.sha)
        XCTAssertEqual(try engine.selection().active?.sha, selected.active?.sha)
        try await Builder(paths: paths).verifyTools(.mac, session)
        try await Builder(paths: paths).verifyTools(.mobile, session)

        guard env["FLEX_SMOKE_UPDATE"] == "1",
              let latest = revisions.first(where: { $0.sha != selected.active?.sha }) else { return }
        let update = try await engine.install(latest, using: session, status: { print($0) }, log: { print($0) })
        XCTAssertEqual(update.active?.sha, latest.sha)
        XCTAssertEqual(update.previous?.sha, selected.active?.sha)
        let rollback = try await engine.install(.recommended, using: session, status: { print($0) }, log: { print($0) })
        XCTAssertEqual(rollback.active?.sha, selected.active?.sha)
        XCTAssertEqual(rollback.previous?.sha, latest.sha)
    }
}
