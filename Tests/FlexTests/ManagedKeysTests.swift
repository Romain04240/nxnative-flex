import Foundation
import XCTest
import Darwin
@testable import Flex

final class TestKeyVault: KeyVault, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: Data] = [:]
    private var reads = 0
    private var interrupt = false
    var readCount: Int { lock.withLock { reads } }

    func read(_ id: UUID) throws -> Data? {
        lock.withLock { reads += 1; return keys[id] }
    }

    func insert(_ data: Data, for id: UUID) throws {
        try lock.withLock {
            if let value = keys[id], value != data { throw KeychainKeyError.conflict }
            keys[id] = data
            if interrupt {
                interrupt = false
                throw KeychainKeyError.unavailable
            }
        }
    }

    func remove(_ id: UUID) throws { lock.withLock { _ = keys.removeValue(forKey: id) } }
    func interruptNextInsert() { lock.withLock { interrupt = true } }
}

private final class EngineLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines = [String]()
    func append(_ line: String) { lock.withLock { lines.append(line) } }
    var output: String { lock.withLock { lines.joined(separator: "\n") } }
}

final class ManagedKeysTests: XCTestCase {
    private func workspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("FlexKeys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    @MainActor
    func testCatalogueAddsSelectsDeduplicatesAndProtectsReferencedVersions() async throws {
        let root = try workspace()
        let vault = TestKeyVault()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let store = FlexStore(paths: paths, vault: vault)
        let one = root.appendingPathComponent("first.keys")
        let two = root.appendingPathComponent("second.keys")
        try Data("first-fixture".utf8).write(to: one)
        try Data("second-fixture".utf8).write(to: two)

        await store.addKey(one, name: "First")
        let first = try XCTUnwrap(store.options.keyID)
        store.saveProfile("Pinned")
        await store.addKey(two, name: "Second")
        let second = try XCTUnwrap(store.options.keyID)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(store.configuration.profiles.first?.options.keyID, first)
        await store.addKey(one, name: "Duplicate")
        XCTAssertEqual(store.configuration.versions.count, 2)
        XCTAssertEqual(store.options.keyID, first)
        await store.removeKey(first)
        XCTAssertNotNil(try vault.read(first))
        XCTAssertEqual(store.keyUsage(first).profiles, 1)
        store.renameKey(second, to: "Updated name")
        XCTAssertEqual(store.configuration.versions.last?.name, "Updated name")
        await store.removeKey(second)
        XCTAssertNil(try vault.read(second))
        XCTAssertTrue(FileManager.default.fileExists(atPath: two.path))
        let saved = try String(contentsOf: paths.config, encoding: .utf8)
        XCTAssertFalse(saved.contains(one.path))
        XCTAssertFalse(saved.contains("first-fixture"))
    }

    @MainActor
    func testMigrationRecoversLegacyReferencesAfterRestartAndMissingSource() async throws {
        let root = try workspace()
        let vault = TestKeyVault()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let present = root.appendingPathComponent("present.keys")
        let missing = root.appendingPathComponent("missing.keys")
        let moved = root.appendingPathComponent("moved.keys")
        try Data("key-one".utf8).write(to: present)
        try Data("key-two".utf8).write(to: moved)
        var legacy = Configuration()
        legacy.keys = [present.path]
        legacy.options.key = present.path
        legacy.profiles = [Profile(name: "Mobile", options: BuildOptions(key: missing.path))]
        let job = Job(id: UUID(), name: "Fixture", inputs: ["/unused"], options: BuildOptions(key: missing.path),
                      revision: .recommended, state: .waiting)
        legacy.jobs = [job]
        try JSONEncoder().encode(legacy).write(to: paths.config)

        var store: FlexStore? = FlexStore(paths: paths, vault: vault)
        XCTAssertEqual(store?.configuration.keys, [present.path])
        XCTAssertNil(store?.options.keyID)
        await store?.migrateLegacyKeys()
        let first = try XCTUnwrap(store?.options.keyID)
        let second = try XCTUnwrap(store?.configuration.jobs.first?.options.keyID)
        XCTAssertEqual(store?.configuration.profiles.first?.options.keyID, second)
        XCTAssertEqual(store?.configuration.jobs.first?.id, job.id)
        XCTAssertEqual(try vault.read(first), Data("key-one".utf8))
        XCTAssertNil(try vault.read(second))
        XCTAssertFalse(try String(contentsOf: paths.config, encoding: .utf8).contains(present.path))
        store = nil
        let reopened = FlexStore(paths: paths, vault: vault)
        XCTAssertEqual(reopened.configuration.jobs.first?.options.keyID, second)
        let pending = try XCTUnwrap(reopened.configuration.versions.first { $0.id == second })
        await reopened.resumeKeyImport(pending, file: moved)
        XCTAssertEqual(try vault.read(second), Data("key-two".utf8))
        XCTAssertEqual(reopened.configuration.versions.filter(\.ready).count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
        let saved = try Data(contentsOf: paths.config)
        struct OldCatalogue: Decodable { let keys: [String] }
        XCTAssertThrowsError(try JSONDecoder().decode(OldCatalogue.self, from: saved))
    }

    func testEngineReceivesPrivateKeyAndLogsOnlySanitizedProgress() async throws {
        let root = try workspace()
        let vault = TestKeyVault()
        let builder = Builder(paths: FlexPaths(support: root, cache: root), vault: vault)
        let key = UUID()
        try vault.insert(Data("fixture-secret-marker".utf8), for: key)
        let file = root.appendingPathComponent("build_ipa_from_nsp.py")
        try """
        test "$2" = --keys || exit 21
        test "$(/usr/bin/stat -f '%Lp' "$3")" = 600 || exit 22
        test "$(/bin/cat "$3")" = fixture-secret-marker || exit 23
        echo fixture-secret-marker
        echo '{"ev":"stage","name":"fixture-secret-marker","k":1,"n":2}'
        exit "$1"
        """.write(to: file, atomically: true, encoding: .utf8)
        let interpreter = URL(fileURLWithPath: "/bin/zsh")
        let lines = EngineLines()
        for code in ["0", "5"] {
            do {
                try await builder.runEngine(python: interpreter, arguments: [file.path, code], root: root,
                                            staging: root, keyID: key, session: CommandSession(), line: lines.append)
                XCTAssertEqual(code, "0")
            } catch {
                XCTAssertEqual(code, "5")
                XCTAssertFalse(error.localizedDescription.contains("fixture-secret-marker"))
            }
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("KeyUses").path), [])
        }
        XCTAssertTrue(lines.output.contains("stage"))
        XCTAssertFalse(lines.output.contains("fixture-secret-marker"))
        let reads = vault.readCount
        try await builder.runEngine(python: interpreter, arguments: ["-c", "true"], root: root,
                                    staging: root, keyID: nil, session: CommandSession(), line: { _ in })
        XCTAssertEqual(vault.readCount, reads)
    }

    func testCancellingEngineRemovesKey() async throws {
        let root = try workspace()
        let vault = TestKeyVault()
        let id = UUID()
        try vault.insert(Data("temporary-fixture".utf8), for: id)
        let builder = Builder(paths: FlexPaths(support: root, cache: root), vault: vault)
        let script = root.appendingPathComponent("build_ipa_from_nsp.py")
        let signal = root.appendingPathComponent("started")
        try """
        test -s "$3" || exit 21
        : > "$1"
        while true; do /bin/sleep 0.05; done
        """.write(to: script, atomically: true, encoding: .utf8)
        let session = CommandSession()
        defer { session.cancel() }
        let task = Task {
            try await builder.runEngine(python: URL(fileURLWithPath: "/bin/zsh"),
                                        arguments: [script.path, signal.path], root: root,
                                        staging: root, keyID: id, session: session, line: { _ in })
        }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: signal.path) {
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: signal.path))
        session.cancel()
        do {
            try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("KeyUses").path), [])
    }

    @MainActor
    func testUnsignedStartupAndRejectedMigrationPreserveLegacyConfiguration() async throws {
        let root = try workspace()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        var legacy = Configuration()
        legacy.keys = ["/fixture/prod.keys"]
        legacy.options.key = "/fixture/prod.keys"
        let before = try JSONEncoder().encode(legacy)
        try before.write(to: paths.config)
        XCTAssertTrue(FlexPaths().support.lastPathComponent.hasSuffix(" Development"))
        let store = FlexStore(paths: paths)
        XCTAssertEqual(try Data(contentsOf: paths.config), before)
        await store.migrateLegacyKeys()
        XCTAssertEqual(try Data(contentsOf: paths.config), before)
        XCTAssertTrue(store.canMigrateKeys)
    }

    @MainActor
    func testResumeNewKeyWithoutOriginalAfterVaultWrite() async throws {
        let root = try workspace()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let vault = TestKeyVault()
        let file = root.appendingPathComponent("source.keys")
        let bytes = Data("pending synthetic".utf8)
        try bytes.write(to: file)
        var first: FlexStore? = FlexStore(paths: paths, vault: vault)
        vault.interruptNextInsert()
        await first?.addKey(file, name: "Pending")
        let pending = try XCTUnwrap(first?.configuration.versions.first)
        XCTAssertFalse(pending.ready)
        first = nil
        try FileManager.default.removeItem(at: file)
        let reopened = FlexStore(paths: paths, vault: vault)
        let needsFile = await reopened.resumeKeyImport(pending)
        XCTAssertFalse(needsFile)
        XCTAssertTrue(reopened.configuration.versions.first?.ready == true)
        XCTAssertEqual(try vault.read(pending.id), bytes)
        XCTAssertEqual(reopened.options.keyID, pending.id)
    }

    @MainActor
    func testFailedLegacyMigrationPreservesOldSettingsUntilVerifiedReplay() async throws {
        struct OldCatalogue: Codable {
            var options: BuildOptions
            let keys: [String]
            let jobs: [Job]
            let profiles: [Profile]
        }
        let root = try workspace()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let file = root.appendingPathComponent("prod.keys")
        let vault = TestKeyVault()
        var legacy = Configuration()
        legacy.keys = [file.path]
        legacy.options.key = file.path
        legacy.profiles = [Profile(name: "Legacy profile", options: BuildOptions(key: file.path))]
        legacy.jobs = [Job(id: UUID(), name: "Legacy task", inputs: [root.appendingPathComponent("missing.nsp").path],
                           options: BuildOptions(key: file.path), revision: .recommended, state: .waiting)]
        try JSONEncoder().encode(legacy).write(to: paths.config)

        var store: FlexStore? = FlexStore(paths: paths, vault: vault)
        await store?.migrateLegacyKeys()
        let pending = try XCTUnwrap(store?.configuration.versions.first)
        XCTAssertFalse(pending.ready)
        XCTAssertNil(try vault.read(pending.id))
        XCTAssertEqual(try JSONDecoder().decode(OldCatalogue.self, from: Data(contentsOf: paths.config)).keys, [file.path])

        try Data("legacy fixture".utf8).write(to: file)
        vault.interruptNextInsert()
        await store?.migrateLegacyKeys()
        XCTAssertEqual(store?.configuration.versions.first?.id, pending.id)
        XCTAssertEqual(try JSONDecoder().decode(OldCatalogue.self, from: Data(contentsOf: paths.config)).keys, [file.path])
        store = nil
        // An older release rewrites its own schema, which does not preserve keyVersions.
        var oldSave = try JSONDecoder().decode(OldCatalogue.self, from: Data(contentsOf: paths.config))
        oldSave.options.showFPS = true
        try JSONEncoder().encode(oldSave).write(to: paths.config, options: .atomic)
        let journal = paths.support.appendingPathComponent("key-imports.json")
        XCTAssertFalse(try String(contentsOf: journal, encoding: .utf8).contains("legacy fixture"))
        try FileManager.default.removeItem(at: file)
        let reopened = FlexStore(paths: paths, vault: vault)
        XCTAssertEqual(reopened.keyUsage(pending.id).profiles, 1)
        XCTAssertEqual(reopened.keyUsage(pending.id).jobs, 1)
        await reopened.removeKey(pending.id)
        XCTAssertNotNil(reopened.error)
        XCTAssertEqual(try vault.read(pending.id), Data("legacy fixture".utf8))
        await reopened.migrateLegacyKeys()
        XCTAssertEqual(reopened.options.keyID, pending.id)
        XCTAssertTrue(reopened.configuration.versions.first?.ready == true)
        XCTAssertTrue(reopened.options.showFPS)
        XCTAssertEqual(try vault.read(pending.id), Data("legacy fixture".utf8))
        XCTAssertThrowsError(try JSONDecoder().decode(OldCatalogue.self, from: Data(contentsOf: paths.config)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: journal.path))
    }

    @MainActor
    func testFirstNewImportCanShareTheBasenameOfALegacyKey() async throws {
        let root = try workspace()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let incoming = root.appendingPathComponent("prod.keys")
        let old = root.appendingPathComponent("External/prod.keys")
        try Data("new fixture".utf8).write(to: incoming)
        var legacy = Configuration()
        legacy.keys = [old.path]
        legacy.options.key = old.path
        try JSONEncoder().encode(legacy).write(to: paths.config)
        let vault = TestKeyVault()
        let store = FlexStore(paths: paths, vault: vault)
        await store.addKey(incoming, name: "prod.keys")
        let selected = try XCTUnwrap(store.options.keyID)
        XCTAssertNil(store.error)
        XCTAssertEqual(try vault.read(selected), Data("new fixture".utf8))
        let legacyEntry = try XCTUnwrap(store.configuration.versions.first { $0.legacyPath == old.path })
        XCTAssertNotEqual(legacyEntry.name, "prod.keys")
        XCTAssertFalse(legacyEntry.ready)
    }

    @MainActor
    func testQueueCanChooseKeyWhenFolderChangesAndReleaseKeyAfterReconnect() async throws {
        let root = try workspace()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let source = root.appendingPathComponent("fixture.keys")
        let connected = root.appendingPathComponent("Connected")
        let disconnected = root.appendingPathComponent("Disconnected")
        try Data("key fixture".utf8).write(to: source)
        try FileManager.default.createDirectory(at: connected, withIntermediateDirectories: false)
        try Data().write(to: connected.appendingPathComponent("game.nup"))
        var legacy = Configuration()
        legacy.keys = [source.path]
        legacy.jobs = [connected, disconnected].map {
            Job(id: UUID(), name: $0.lastPathComponent, inputs: [$0.path],
                options: BuildOptions(platform: .mac, destination: root.path, key: source.path),
                revision: .recommended, state: .waiting)
        }
        try JSONEncoder().encode(legacy).write(to: paths.config)
        let vault = TestKeyVault()
        let store = FlexStore(paths: paths, vault: vault)
        await store.migrateLegacyKeys()
        let id = try XCTUnwrap(store.configuration.versions.first?.id)
        let unencrypted = try XCTUnwrap(store.configuration.jobs.first)
        XCTAssertEqual(unencrypted.needsBuildKey, false)
        XCTAssertNil(unencrypted.options.keyID)
        XCTAssertEqual(store.keyUsage(id).jobs, 1)

        try FileManager.default.createDirectory(at: disconnected, withIntermediateDirectories: false)
        try Data().write(to: disconnected.appendingPathComponent("game.nup"))
        await store.removeKey(id)
        XCTAssertNil(try vault.read(id))
        XCTAssertEqual(store.configuration.jobs.last?.needsBuildKey, false)

        let encrypted = connected.appendingPathComponent("game.nsp")
        try Data().write(to: encrypted)
        XCTAssertThrowsError(try Builder.validate(inputs: unencrypted.inputs, options: unencrypted.options))
        XCTAssertTrue(unencrypted.canChooseBuildKey)
        await store.addKey(source, name: "Replacement")
        let replacement = try XCTUnwrap(store.options.keyID)
        store.replaceJobKey(unencrypted.id, with: replacement)
        let updated = try XCTUnwrap(store.configuration.jobs.first)
        XCTAssertEqual(updated.id, unencrypted.id)
        XCTAssertEqual(try Builder.validate(inputs: updated.inputs, options: updated.options).first?.lastPathComponent, encrypted.lastPathComponent)
    }

    @MainActor
    func testUnreadablePackageProtectsQueuedKeyFromRemoval() async throws {
        try await checkUnavailablePackageProtectsQueuedKey(linked: false)
    }

    @MainActor
    func testDisconnectedPackageLinkProtectsQueuedKeyFromRemoval() async throws {
        try await checkUnavailablePackageProtectsQueuedKey(linked: true)
    }

    @MainActor
    private func checkUnavailablePackageProtectsQueuedKey(linked: Bool) async throws {
        let root = try workspace()
        let folder = root.appendingPathComponent("Game")
        let source = root.appendingPathComponent("fixture.keys")
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let encrypted = folder.appendingPathComponent("game.nsp")
        let connected = root.appendingPathComponent("Connected.nsp")
        let offline = root.appendingPathComponent("Offline.nsp")
        if linked {
            try Data().write(to: connected)
            try FileManager.default.createSymbolicLink(at: encrypted, withDestinationURL: connected)
        } else {
            try Data().write(to: encrypted)
        }
        try Data().write(to: folder.appendingPathComponent("game.nup"))
        let bytes = Data("synthetic key".utf8)
        try bytes.write(to: source)
        var legacy = Configuration()
        legacy.keys = [source.path]
        legacy.jobs = [Job(id: UUID(), name: "Mixed folder", inputs: [folder.path],
                           options: BuildOptions(platform: .mac, destination: root.path, key: source.path),
                           revision: .recommended, state: .waiting)]
        try JSONEncoder().encode(legacy).write(to: paths.config)
        let vault = TestKeyVault()
        let store = FlexStore(paths: paths, vault: vault)
        await store.migrateLegacyKeys()
        let id = try XCTUnwrap(store.configuration.jobs.first?.options.keyID)
        if linked { try FileManager.default.moveItem(at: connected, to: offline) }
        else { XCTAssertEqual(chmod(encrypted.path, 0), 0) }
        defer { if !linked { _ = chmod(encrypted.path, 0o600) } }
        XCTAssertFalse(FileManager.default.isReadableFile(atPath: encrypted.path))

        await store.removeKey(id)
        let job = try XCTUnwrap(store.configuration.jobs.first)
        XCTAssertNil(job.needsBuildKey)
        XCTAssertEqual(job.options.keyID, id)
        XCTAssertEqual(try vault.read(id), bytes)
        if linked { try FileManager.default.moveItem(at: offline, to: connected) }
        else { XCTAssertEqual(chmod(encrypted.path, 0o600), 0) }
        let selected = try Builder.validate(inputs: job.inputs, options: job.options).first
        XCTAssertEqual(selected?.resolvingSymlinksInPath(), encrypted.resolvingSymlinksInPath())
    }

    @MainActor
    func testApprovalIsScopedToJobAndKeyAndUnencryptedJobDoesNotHoldKey() async throws {
        let root = try workspace()
        let paths = FlexPaths(support: root, cache: root.appendingPathComponent("Cache"))
        let file = root.appendingPathComponent("old.keys")
        let nup = root.appendingPathComponent("game.nup")
        try Data("first synthetic".utf8).write(to: file)
        try Data().write(to: nup)
        let revision = Revision(sha: String(repeating: "a", count: 40), date: "", subject: "Fixture")
        let first = Job(id: UUID(), name: "First", inputs: ["/fixture/first.nsp"],
                        options: BuildOptions(key: file.path), revision: revision, state: .waiting)
        let second = Job(id: UUID(), name: "Second", inputs: ["/fixture/second.nsp"],
                         options: BuildOptions(key: file.path), revision: revision, state: .waiting)
        let unencrypted = Job(id: UUID(), name: "NUP", inputs: [nup.path],
                              options: BuildOptions(key: file.path), revision: revision, state: .waiting)
        var config = Configuration()
        config.jobs = [first, second, unencrypted]
        try JSONEncoder().encode(config).write(to: paths.config)
        let store = FlexStore(paths: paths, vault: TestKeyVault())
        await store.migrateLegacyKeys()
        let jobs = store.configuration.jobs
        let key = try XCTUnwrap(jobs.first?.options.keyID)
        XCTAssertNil(jobs[2].options.keyID)
        XCTAssertEqual(jobs[2].needsBuildKey, false)
        XCTAssertEqual(store.keyUsage(key).jobs, 2)
        store.approveKeyRevision(jobs[0])
        XCTAssertTrue(store.isKeyRevisionApproved(store.configuration.jobs[0]))
        XCTAssertFalse(store.isKeyRevisionApproved(store.configuration.jobs[1]))
        let new = root.appendingPathComponent("new.keys")
        try Data("next synthetic".utf8).write(to: new)
        await store.addKey(new, name: "Next")
        let replacement = try XCTUnwrap(store.options.keyID)
        store.replaceJobKey(first.id, with: replacement)
        XCTAssertFalse(store.isKeyRevisionApproved(store.configuration.jobs[0]))
    }

    @MainActor
    func testDeniedRemovalCanRecoverEvenWithCorruptConfiguration() async throws {
        let root = try workspace()
        let cache = root.appendingPathComponent("Cache")
        let paths = FlexPaths(support: root, cache: cache)
        let vault = TestKeyVault()
        let id = UUID()
        try vault.insert(Data("synthetic".utf8), for: id)
        let script = root.appendingPathComponent("build_ipa_from_nsp.py")
        try """
        test "$1" = --keys || exit 21
        /bin/chmod 500 "$(/usr/bin/dirname "$2")"
        exit 6
        """.write(to: script, atomically: true, encoding: .utf8)
        let builder = Builder(paths: paths, vault: vault)
        do {
            try await builder.runEngine(python: URL(fileURLWithPath: "/bin/zsh"), arguments: [script.path],
                                        root: root, staging: root, keyID: id, session: CommandSession(), line: { _ in })
            XCTFail("Expected engine failure")
        } catch {
            XCTAssertEqual(error.localizedDescription, "NxNative could not build with the selected key version and game files.")
        }
        let parent = cache.appendingPathComponent("KeyUses")
        let use = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil).first)
        defer { _ = chmod(use.path, 0o700) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: use.appendingPathComponent("prod.keys").path))
        try Data("corrupt configuration".utf8).write(to: paths.config)
        let reopened = FlexStore(paths: paths, vault: vault)
        XCTAssertTrue(reopened.keyCleanupPending)
        XCTAssertNotNil(reopened.configurationError)
        XCTAssertEqual(chmod(use.path, 0o700), 0)
        reopened.retryKeyCleanup()
        XCTAssertFalse(reopened.keyCleanupPending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: use.path))
    }

    func testForcedQuitStopsReparentedKeyReader() async throws {
        try await checkForcedQuitStopsReparentedKeyReader(scanTimeout: false)
    }

    func testForcedQuitStopsEngineAndReaderAfterScanTimeout() async throws {
        try await checkForcedQuitStopsReparentedKeyReader(scanTimeout: true)
    }

    func testForcedQuitStopsGroupAfterEngineLeaderExits() async throws {
        try await checkForcedQuitStopsReparentedKeyReader(scanTimeout: false, detached: false)
    }

    func testForcedQuitStopsDetachedWorkerAfterItClosesKey() async throws {
        try await checkForcedQuitStopsReparentedKeyReader(scanTimeout: false, closedKey: true)
    }

    func testNormalCleanupLeavesUnrelatedKeyReaderRunning() async throws {
        let root = try workspace()
        let keyUse = KeyUse(cache: root)
        let use = try keyUse.begin()
        let test = #"""
        import os, pathlib, subprocess, sys, time

        base = pathlib.Path(sys.argv[1])
        use = pathlib.Path(sys.argv[2])
        ready = base / "external-ready"
        engine = '''
        import pathlib, sys, time
        deadline = time.monotonic() + 5
        while not pathlib.Path(sys.argv[1]).exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        sys.exit(0 if pathlib.Path(sys.argv[1]).exists() else 2)
        '''
        reader = '''
        import pathlib, sys, time
        path = pathlib.Path(sys.argv[1])
        deadline = time.monotonic() + 5
        while not path.exists() and time.monotonic() < deadline:
            time.sleep(0.01)
        with path.open("rb") as key:
            assert key.read() == b"fixture"
            pathlib.Path(sys.argv[2]).touch()
            time.sleep(15)
        '''
        worker = subprocess.Popen([sys.executable, "-c", sys.argv[3], str(use), str(os.getpid()), "7",
                                   sys.executable, "-c", engine, str(ready)], stdin=subprocess.PIPE)
        external = subprocess.Popen(
            [sys.executable, "-c", reader, str(use / "prod.keys"), str(ready)],
            env={"PATH": "/usr/bin:/bin"}
        )
        try:
            assert worker.communicate(b"fixture", timeout=13)[0] is None
            assert worker.returncode == 1 and ready.exists()
            assert external.poll() is None
            assert not (use / "prod.keys").exists()
            assert len((use / "lease").read_bytes()) == 36
        finally:
            for process in (external, worker):
                if process.poll() is None:
                    process.kill()
                process.wait(timeout=2)
        """#
        let command = CommandSession()
        _ = try await command.run("/usr/bin/python3", ["-c", test, root.path, use.path, KeyUse.supervisor])
        XCTAssertFalse(keyUse.recover())
    }

    func testUnresolvedReaderIsNotReportedCleanInTheSameBoot() async throws {
        let root = try workspace()
        let keyUse = KeyUse(cache: root)
        let use = try keyUse.begin()
        let record = use.appendingPathComponent("lease")
        let session = CommandSession()
        let boot = try await session.run("/usr/sbin/sysctl", ["-n", "kern.bootsessionuuid"])
        try Data(boot.trimmingCharacters(in: .whitespacesAndNewlines).utf8).write(to: record)
        XCTAssertFalse(keyUse.recover())
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.path))
        try Data(UUID().uuidString.utf8).write(to: record)
        XCTAssertTrue(keyUse.recover())
        XCTAssertFalse(FileManager.default.fileExists(atPath: use.path))
    }

    private func checkForcedQuitStopsReparentedKeyReader(
        scanTimeout: Bool, detached: Bool = true, closedKey: Bool = false
    ) async throws {
        let root = try workspace()
        let lease = KeyUse(cache: root)
        let use = try lease.begin()
        let ready = root.appendingPathComponent("ready")
        let leaked = root.appendingPathComponent("late-read")
        let engine = root.appendingPathComponent("build_ipa_from_nsp.py")
        let enginePID = root.appendingPathComponent("engine-pid")
        try #"""
        import os, pathlib, signal, subprocess, sys, time
        detached = sys.argv[4] != "group"
        if sys.argv[4] == "detached":
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
        pathlib.Path(sys.argv[3]).write_text(str(os.getpid()))
        reader = '''
        import os, pathlib, signal, sys, time
        if sys.argv[4] != "detached":
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            data = pathlib.Path(sys.argv[3]).read_bytes()
            pathlib.Path(sys.argv[1]).write_text(str(os.getpid()))
            time.sleep(17)
            pathlib.Path(sys.argv[2]).write_bytes(data)
        else:
            with open(sys.argv[3], "rb") as key:
                pathlib.Path(sys.argv[1]).write_text(str(os.getpid()))
                time.sleep(17)
                pathlib.Path(sys.argv[2]).write_bytes(key.read())
        '''
        arguments = [reader, sys.argv[1], sys.argv[2], sys.argv[-1], sys.argv[4]]
        if detached:
            subprocess.run([sys.executable, "-c", '''
        import subprocess, sys
        subprocess.Popen([sys.executable, "-c", *sys.argv[1:]], start_new_session=True)
        ''', *arguments], check=True)
        else:
            subprocess.Popen([sys.executable, "-c", *arguments])
        time.sleep(21)
        """#.write(to: engine, atomically: true, encoding: .utf8)
        let supervisor = scanTimeout ? KeyUse.supervisor.replacingOccurrences(of: "    rows = subprocess.check_output(", with: """
            marker = os.path.join(os.path.dirname(os.path.dirname(use)), "scan-timeout")
            if not os.path.exists(marker):
                open(marker, "w").close()
                raise subprocess.TimeoutExpired("/usr/sbin/lsof", 1)
            rows = subprocess.check_output(
        """) : KeyUse.supervisor
        let lead = Process()
        lead.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        lead.arguments = ["-c", """
        import os, subprocess, sys, time
        worker = subprocess.Popen([sys.executable, "-c", sys.argv[1], sys.argv[2], str(os.getpid()), "7",
                                   sys.executable, *sys.argv[3:]], stdin=subprocess.PIPE)
        worker.stdin.write(b"fixture")
        worker.stdin.close()
        time.sleep(22)
        """, supervisor, use.path, engine.path, ready.path, leaked.path, enginePID.path,
            closedKey ? "closed-detached" : (detached ? "detached" : "group")]
        try lead.run()
        var forced = false
        defer {
            if !forced, lead.isRunning { lead.terminate() }
        }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: ready.path) {
            try await Task.sleep(for: .milliseconds(50))
        }
        let reader = try String(contentsOf: ready, encoding: .utf8)
        let direct = try String(contentsOf: enginePID, encoding: .utf8)
        let observer = CommandSession()
        if detached {
            for _ in 0..<20 {
                let ppid = try await observer.run("/bin/ps", ["-p", reader, "-o", "ppid="])
                if ppid.trimmingCharacters(in: .whitespacesAndNewlines) == "1" { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let parent = try await observer.run("/bin/ps", ["-p", reader, "-o", "ppid="])
            XCTAssertEqual(parent.trimmingCharacters(in: .whitespacesAndNewlines), "1")
        } else {
            let group = try await observer.run("/bin/ps", ["-p", reader, "-o", "pgid="])
            XCTAssertEqual(group.trimmingCharacters(in: .whitespacesAndNewlines), direct)
        }
        XCTAssertEqual(kill(lead.processIdentifier, SIGKILL), 0)
        forced = true
        if scanTimeout {
            let marker = root.appendingPathComponent("scan-timeout")
            for _ in 0..<220 where !FileManager.default.fileExists(atPath: marker.path) {
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        }
        for _ in 0..<190 where !lease.recover() { try await Task.sleep(for: .milliseconds(70)) }
        XCTAssertTrue(lease.recover())
        for pid in [reader, direct] {
            let state = (try? await observer.run("/bin/ps", ["-p", pid, "-o", "stat="])) ?? ""
            XCTAssertTrue(state.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          state.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("Z"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: leaked.path))
    }
}
