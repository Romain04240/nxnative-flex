import Foundation
import XCTest
@testable import Flex

final class ExportSafety: XCTestCase {
    func testExistingExportRemainsIntactAndPublishedPathRecovers() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Test-\(UUID().uuidString)")
        let export = root.appendingPathComponent("Export", isDirectory: true)
        let staging = export.appendingPathComponent(".NXNativeFlex-Test", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root)
        let journal = ExportJournal(paths: paths)
        let existing = export.appendingPathComponent("Game.ipa")
        let prepared = staging.appendingPathComponent("Game.ipa")
        try Data("Existing".utf8).write(to: existing)
        try Data("New".utf8).write(to: prepared)
        let job = Job(id: UUID(), name: "Game", inputs: [],
                      options: BuildOptions(destination: export.path), revision: .recommended, state: .running)
        let published = try journal.publish(prepared, for: job)
        XCTAssertEqual(published.lastPathComponent, "Game 2.ipa")
        XCTAssertEqual(try Data(contentsOf: existing), Data("Existing".utf8))
        XCTAssertEqual(try journal.recover(job), published)
        XCTAssertFalse(journal.canClean(staging, for: job))
        journal.acknowledge(job)
        XCTAssertNil(try journal.recover(job))
        XCTAssertTrue(fm.fileExists(atPath: published.path))
    }

    @MainActor
    func testInterruptedInstallKeepsPublishedFileAndReclaimsWork() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: base) }
        let paths = FlexPaths(support: base.appendingPathComponent("Support"), cache: base.appendingPathComponent("Cache"))
        let output = base.appendingPathComponent("Output")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let artifact = output.appendingPathComponent("Example.ipa")
        try Data([1, 2, 3]).write(to: artifact)
        var job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(destination: output.path),
                      revision: .recommended, state: .running)
        job.artifact = artifact.path
        job.installed = false
        let journal = ExportJournal(paths: paths)
        let attempt = try journal.begin(job)
        let reinstall = try journal.beginReinstall()
        var configuration = Configuration()
        configuration.jobs = [job]
        try JSONEncoder().encode(configuration).write(to: paths.config)

        let store = FlexStore(paths: paths)
        XCTAssertEqual(store.configuration.jobs.first?.state, .interrupted)
        XCTAssertEqual(store.configuration.jobs.first?.artifact, artifact.path)
        XCTAssertEqual(try Data(contentsOf: artifact), Data([1, 2, 3]))
        XCTAssertFalse(fm.fileExists(atPath: attempt.root.path))
        XCTAssertFalse(fm.fileExists(atPath: reinstall.path))
    }

    @MainActor
    func testSecondStoreCannotReclaimActiveWork() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Lease-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let owner = FlexStore(paths: paths)
        let working = try ExportJournal(paths: paths).beginReinstall()

        let second = FlexStore(paths: paths)
        XCTAssertTrue(owner.canWriteConfiguration)
        XCTAssertFalse(second.canWriteConfiguration)
        XCTAssertTrue(fm.fileExists(atPath: working.path))
        withExtendedLifetime(owner) {}
    }

    @MainActor
    func testBrokenLogKeepsLastConfirmedInstallation() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Log-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let device = Device(id: "test", name: "Test device")
        var job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(),
                      revision: .recommended, state: .finished)
        job.artifact = root.appendingPathComponent("Example.ipa").path
        job.installed = true
        job.installedDevice = device
        var configuration = Configuration()
        configuration.jobs = [job]
        try fm.createDirectory(at: paths.support, withIntermediateDirectories: true)
        try JSONEncoder().encode(configuration).write(to: paths.config)

        let store = FlexStore(paths: paths)
        try fm.createDirectory(at: store.logURL(job), withIntermediateDirectories: true)
        store.installExport(job, on: device)
        for _ in 0..<20 where store.busy { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(store.busy)
        XCTAssertNotNil(store.error)
        XCTAssertEqual(store.configuration.jobs.first?.state, .finished)
        XCTAssertEqual(store.configuration.jobs.first?.installed, true)
        XCTAssertEqual(store.configuration.jobs.first?.installedDevice, device)
    }

    func testUnavailableDestinationCanBeDetachedAndCleanedLater() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Detached-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let output = root.appendingPathComponent("Export")
        let moved = root.appendingPathComponent("Moved")
        let replacement = root.appendingPathComponent("Replacement")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let journal = ExportJournal(paths: paths)
        let job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(destination: output.path),
                      revision: .recommended, state: .interrupted)
        let attempt = try journal.begin(job)
        try fm.moveItem(at: output, to: moved)
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        let replacementStage = output.appendingPathComponent(attempt.staging.lastPathComponent)
        try fm.createDirectory(at: replacementStage, withIntermediateDirectories: false)

        XCTAssertTrue(journal.hasUnresolvedExport(job))
        try journal.detachUnresolvedExport(job)
        try journal.clearDeferredAttempts()
        XCTAssertTrue(fm.fileExists(atPath: replacementStage.path))
        XCTAssertFalse(fm.fileExists(atPath: attempt.root.path))
        try fm.moveItem(at: output, to: replacement)
        try fm.moveItem(at: moved, to: output)
        try journal.clearDeferredAttempts()
        XCTAssertFalse(fm.fileExists(atPath: attempt.staging.path))
    }

    @MainActor
    func testAlteredExportCanBeRemovedWithoutDeletingItsFile() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Integrity-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let staging = root.appendingPathComponent(".NXNativeFlex-Test")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let file = staging.appendingPathComponent("Example.ipa")
        try Data([1]).write(to: file)
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root)
        let journal = ExportJournal(paths: paths)
        let job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(destination: root.path),
                      revision: .recommended, state: .interrupted)
        let digest = try MobileExport.digest(file, using: CommandSession())
        let published = try journal.publish(file, for: job,
            proof: ArtifactProof(identifier: "org.example.test", sha256: digest))
        let handle = try FileHandle(forWritingTo: published)
        try handle.write(contentsOf: Data([2]))
        try handle.close()
        XCTAssertThrowsError(try journal.recover(job))
        var configuration = Configuration()
        configuration.jobs = [job]
        try JSONEncoder().encode(configuration).write(to: paths.config)
        let store = FlexStore(paths: paths)
        store.removeJob(job.id, discardMissingExport: true)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(store.configuration.jobs.isEmpty)
        XCTAssertTrue(store.deferredExports.isEmpty)
        XCTAssertFalse(journal.hasPendingExport(job))
        XCTAssertEqual(try Data(contentsOf: published), Data([2]))
    }

    @MainActor
    func testDeferredIPARecoversWhenDestinationReconnects() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Reconnect-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let output = root.appendingPathComponent("USB")
        let disconnected = root.appendingPathComponent("Disconnected")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(destination: output.path),
                      revision: .recommended, state: .interrupted)
        let journal = ExportJournal(paths: paths)
        let attempt = try journal.begin(job)
        let prepared = attempt.staging.appendingPathComponent("Example.ipa")
        let original = Data([1, 2, 3])
        try original.write(to: prepared)
        let digest = try MobileExport.digest(prepared, using: CommandSession())
        let published = try journal.publish(prepared, for: job,
            proof: ArtifactProof(identifier: "org.example.test", sha256: digest))
        // Restore the on-disk state of an interruption after journaling but before the move.
        try fm.moveItem(at: published, to: prepared)
        try fm.moveItem(at: output, to: disconnected)

        var configuration = Configuration()
        configuration.jobs = [job]
        try JSONEncoder().encode(configuration).write(to: paths.config)
        let store = FlexStore(paths: paths)
        store.removeJob(job.id, discardMissingExport: true)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(store.configuration.jobs.isEmpty)
        XCTAssertEqual(journal.deferredExports(), [DeferredExport(id: job.id, name: "Example.ipa")])
        store.recoverDeferredExport(job.id)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(store.error, "Reconnect the export volume to recover the job.")
        XCTAssertEqual(store.deferredExports.count, 1)

        try fm.moveItem(at: disconnected, to: output)
        try Data([9]).write(to: published)
        store.recoverDeferredExport(job.id)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        let recovered = try XCTUnwrap(store.recoveredExport)
        XCTAssertEqual(recovered.lastPathComponent, "Example 2.ipa")
        XCTAssertEqual(try Data(contentsOf: recovered), original)
        XCTAssertEqual(try Data(contentsOf: published), Data([9]))
        XCTAssertTrue(store.deferredExports.isEmpty)
        XCTAssertTrue(journal.deferredExports().isEmpty)
    }

    @MainActor
    func testRecoveryCanLocateOriginalFolderAtNewPath() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Relocate-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let output = root.appendingPathComponent("Volume")
        let relocated = root.appendingPathComponent("Volume 1")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(destination: output.path),
                      revision: .recommended, state: .interrupted)
        let journal = ExportJournal(paths: paths)
        let attempt = try journal.begin(job)
        let staged = attempt.staging.appendingPathComponent("Example.ipa")
        let original = Data([1, 2, 3])
        try original.write(to: staged)
        let digest = try MobileExport.digest(staged, using: CommandSession())
        let published = try journal.publish(staged, for: job,
            proof: ArtifactProof(identifier: "org.example.test", sha256: digest))
        try fm.moveItem(at: published, to: staged)
        try fm.moveItem(at: output, to: relocated)
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        try Data([9]).write(to: published)
        let localCopy = relocated.appendingPathComponent("Example.ipa")
        try Data([8]).write(to: localCopy)
        try journal.detachUnresolvedExport(job)

        let store = FlexStore(paths: paths)
        XCTAssertEqual(store.deferredExports.count, 1)
        store.recoverDeferredExport(job.id, at: output)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(store.error, "Choose the original export folder on the reconnected volume.")
        XCTAssertEqual(store.deferredExports.count, 1)

        let relocatedStaged = relocated.appendingPathComponent(attempt.staging.lastPathComponent)
            .appendingPathComponent("Example.ipa")
        let handle = try FileHandle(forWritingTo: relocatedStaged)
        try handle.write(contentsOf: Data([7]))
        store.recoverDeferredExport(job.id, at: relocated)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(store.error, "The IPA differs from the export saved in this job.")
        XCTAssertEqual(store.deferredExports.count, 1)
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: original)
        try handle.close()
        store.recoverDeferredExport(job.id, at: relocated)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        let recovered = try XCTUnwrap(store.recoveredExport)
        XCTAssertEqual(recovered.path, relocated.appendingPathComponent("Example 2.ipa").path)
        XCTAssertEqual(try Data(contentsOf: recovered), original)
        XCTAssertEqual(try Data(contentsOf: localCopy), Data([8]))
        XCTAssertEqual(try Data(contentsOf: published), Data([9]))
        XCTAssertTrue(store.deferredExports.isEmpty)
    }

    @MainActor
    func testUnrecoverableEntryCanBeForgottenWithoutDeletingItsFiles() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Forget-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let output = root.appendingPathComponent("Exports")
        let temporary = root.appendingPathComponent("Offline")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let job = Job(id: UUID(), name: "Example", inputs: [], options: BuildOptions(destination: output.path),
                      revision: .recommended, state: .interrupted)
        let journal = ExportJournal(paths: paths)
        let attempt = try journal.begin(job)
        let staged = attempt.staging.appendingPathComponent("Example.ipa")
        try Data([1, 2, 3]).write(to: staged)
        let digest = try MobileExport.digest(staged, using: CommandSession())
        let published = try journal.publish(staged, for: job,
            proof: ArtifactProof(identifier: "org.example.test", sha256: digest))
        try fm.moveItem(at: published, to: staged)
        try fm.moveItem(at: output, to: temporary)
        try journal.detachUnresolvedExport(job)
        try fm.moveItem(at: temporary, to: output)
        try Data([2]).write(to: staged)

        let store = FlexStore(paths: paths)
        store.recoverDeferredExport(job.id)
        for _ in 0..<40 where store.busy { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(store.error, "The saved export is unavailable.")
        XCTAssertEqual(store.deferredExports.count, 1)
        store.forgetDeferredExport(job.id)
        XCTAssertTrue(store.deferredExports.isEmpty)
        XCTAssertTrue(journal.deferredExports().isEmpty)
        XCTAssertEqual(try Data(contentsOf: staged), Data([2]))
    }

    func testAbandonedAttemptReclaimsOnlyItsPrivateFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Attempt-\(UUID())")
        let export = root.appendingPathComponent("Export")
        try fm.createDirectory(at: export, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let paths = FlexPaths(support: root.appendingPathComponent("Support"), cache: root.appendingPathComponent("Cache"))
        let journal = ExportJournal(paths: paths)
        let job = Job(id: UUID(), name: "Game", inputs: [], options: BuildOptions(destination: export.path),
                      revision: .recommended, state: .interrupted)
        let publicFile = export.appendingPathComponent("Existing.ipa")
        try Data("keep".utf8).write(to: publicFile)
        let first = try journal.begin(job)
        try Data("partial".utf8).write(to: first.staging.appendingPathComponent("Game.ipa"))
        let second = try journal.begin(job)
        XCTAssertFalse(fm.fileExists(atPath: first.root.path))
        XCTAssertFalse(fm.fileExists(atPath: first.staging.path))
        XCTAssertTrue(fm.fileExists(atPath: second.root.path))
        XCTAssertEqual(try Data(contentsOf: publicFile), Data("keep".utf8))
        try journal.clearAttempt(job)
    }

    func testExtractedGameRejectsNestedSymlinks() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Flex-Test-\(UUID().uuidString)")
        let source = root.appendingPathComponent("Game")
        let base = source.appendingPathComponent("base")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createSymbolicLink(at: base.appendingPathComponent("link"), withDestinationURL: root)
        XCTAssertThrowsError(try Builder.sourceURLs([source.path]))
    }

    func testProvisioningProfileCheckDistinguishesDevices() throws {
        let profile: [String: Any] = [
            "TeamIdentifier": ["ABC123DE45"], "ExpirationDate": Date().addingTimeInterval(3600),
            "Entitlements": ["application-identifier": "ABC123DE45.org.example.*"],
            "ProvisionedDevices": ["TEST-DEVICE"]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
        XCTAssertNoThrow(try MobileExport.verifyProfile(data, team: "ABC123DE45",
                            identifier: "org.example.game", udid: "test-device"))
        XCTAssertThrowsError(try MobileExport.verifyProfile(data, team: "ABC123DE45",
                                 identifier: "org.example.game", udid: "other-device"))
        XCTAssertThrowsError(try MobileExport.verifyProfile(data, team: "ABC123DE45",
                                 identifier: "org.unrelated.game", udid: "test-device"))
    }
}
