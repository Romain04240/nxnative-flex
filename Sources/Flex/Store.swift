import AppKit
import Foundation
import Darwin

private final class LineLog {
    private let handle: FileHandle

    init(_ url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { try Data().write(to: url) }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    func append(_ text: String) {
        try? handle.write(contentsOf: Data((text + "\n").utf8))
    }

    deinit { try? handle.close() }
}

private final class ConfigurationLease {
    private let descriptor: Int32

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("configuration.lock")
        let descriptor = open(file.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let cause = errno
            close(descriptor)
            if cause == EWOULDBLOCK { throw FlexError("NXNative Flex is already using this configuration.") }
            throw POSIXError(POSIXErrorCode(rawValue: cause) ?? .EIO)
        }
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }
}

private struct KeyImportJournal {
    let file: URL

    func pending() throws -> [KeyVersion] {
        do { return try JSONDecoder().decode([KeyVersion].self, from: Data(contentsOf: file)) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        }
    }

    func record(_ version: KeyVersion) throws {
        var imports = try pending()
        imports.removeAll { $0.id == version.id }
        imports.append(version)
        try JSONEncoder().encode(imports).write(to: file, options: .atomic)
    }

    func finish(_ id: UUID) throws {
        let imports = try pending()
        let remaining = imports.filter { $0.id != id }
        guard remaining.count != imports.count else { return }
        if remaining.isEmpty { try FileManager.default.removeItem(at: file) }
        else { try JSONEncoder().encode(remaining).write(to: file, options: .atomic) }
    }
}

struct QueueOutcome {
    private var completed = 0
    private var incomplete = 0
    private var failed = 0

    mutating func include(_ job: Job?) {
        guard let job, job.state == .finished else {
            if job?.state != .cancelled { failed += 1 }
            return
        }
        if job.installed == false { incomplete += 1 } else { completed += 1 }
    }

    var parts: [(String, Int)] {
        [
            (completed == 1 ? "completed task" : "completed tasks", completed),
            (incomplete == 1 ? "incomplete installation" : "incomplete installations", incomplete),
            (failed == 1 ? "error" : "errors", failed)
        ].filter { $0.1 > 0 }
    }
}

@MainActor
final class FlexStore: ObservableObject {
    @Published private(set) var configuration = Configuration()
    @Published private(set) var engine = EngineSelection()
    @Published private(set) var revisions: [Revision] = []
    @Published private(set) var devices: [Device] = []
    @Published private(set) var simulators: [Simulator] = []
    @Published private(set) var devicesScanned = false
    @Published private(set) var simulatorsScanned = false
    @Published private(set) var queueOutcome: QueueOutcome?
    @Published private(set) var deferredExports: [DeferredExport] = []
    @Published private(set) var recoveredExport: URL?
    @Published private(set) var configurationError: String?
    @Published private(set) var teams: [String] = []
    @Published private(set) var ipaPreview: IPAMetadata?
    @Published private(set) var ipaSource: URL?
    private var environmentChecked = false
    @Published private(set) var busy = false
    @Published private(set) var queueRunning = false
    @Published private(set) var status = ""
    @Published private(set) var progress: BuildProgress?
    @Published private(set) var error: String?
    @Published private(set) var activeJob: UUID?
    @Published private(set) var canWriteConfiguration = true
    @Published private(set) var keyCleanupPending = false

    private var configurationLease: ConfigurationLease?
    let paths: FlexPaths
    private let vault: any KeyVault
    private var keyImports: KeyImportJournal { KeyImportJournal(file: paths.support.appendingPathComponent("key-imports.json")) }
    private var manager: Engine { Engine(paths: paths) }
    private var builder: Builder { Builder(paths: paths, vault: vault) }
    private var session: CommandSession?
    private var generation: UUID?
    var options: BuildOptions { configuration.options }
    var canCancel: Bool { session != nil && status != "Installing on device" }
    var canMigrateKeys: Bool {
        configuration.hasLegacyKeys || configuration.versions.contains { $0.legacyPath != nil && $0.removing != true }
    }
    var engineLog: URL { paths.logs.appendingPathComponent("Moteur.log") }

    init(paths: FlexPaths = FlexPaths(), vault: any KeyVault = KeychainKeys()) {
        self.paths = paths
        self.vault = vault
        do {
            configurationLease = try ConfigurationLease(directory: paths.support)
        } catch {
            canWriteConfiguration = false
            configurationError = error.localizedDescription
            return
        }
        retryKeyCleanup()
        let journal = ExportJournal(paths: paths)
        do {
            try journal.clearReinstalls()
            try journal.clearDeferredAttempts()
        } catch { self.error = error.localizedDescription }
        deferredExports = journal.deferredExports()
        do {
            if FileManager.default.fileExists(atPath: paths.config.path) {
                configuration = try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: paths.config))
            }
            var recovered = configuration
            let known = Set(recovered.versions.map(\.id))
            recovered.versions.append(contentsOf: try keyImports.pending().filter { !known.contains($0.id) })
            for index in recovered.jobs.indices {
                if recovered.jobs[index].state == .running {
                    recovered.jobs[index].state = .interrupted
                }
                do { try journal.clearAttempt(recovered.jobs[index]) }
                catch { self.error = error.localizedDescription }
            }
            if recovered.jobs.map(\.state) != configuration.jobs.map(\.state) { save(recovered) }
            else { configuration = recovered }
        } catch {
            canWriteConfiguration = false
            configurationError = error.localizedDescription
        }
        do { engine = try manager.selection() } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    private func save(_ next: Configuration) -> Bool {
        guard canWriteConfiguration else { return false }
        do {
            try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(next).write(to: paths.config, options: .atomic)
            configuration = next
            return true
        } catch {
            canWriteConfiguration = false
            configurationError = error.localizedDescription
            return false
        }
    }

    func updateOptions(_ options: BuildOptions) {
        var next = configuration
        next.options = options
        save(next)
    }

    func addKey(_ url: URL, name: String) async {
        await manageKeys {
            let name = try Self.keyName(name)
            try await importKey(KeyVersion(name: name, selectOnImport: true), from: url)
        }
    }

    @discardableResult
    func resumeKeyImport(_ version: KeyVersion, file: URL? = nil) async -> Bool {
        var changeFile = false
        await manageKeys {
            guard let current = configuration.versions.first(where: { $0.id == version.id }),
                  current.importedAt == nil, current.removing != true else { return }
            if file == nil {
                let vault = self.vault
                let id = current.id
                guard try await Task.detached(operation: { try vault.read(id) }).value != nil else {
                    changeFile = true
                    return
                }
            }
            try await importKey(current, from: file, recoverExisting: file == nil)
        }
        return changeFile
    }

    func migrateLegacyKeys() async {
        await manageKeys {
            try await prepareLegacyMigration()
            var firstError: Error?
            for version in configuration.versions where version.legacyPath != nil && version.removing != true {
                guard canWriteConfiguration, let path = version.legacyPath else { break }
                do {
                    try await importKey(version, from: URL(fileURLWithPath: path), recoverExisting: true)
                }
                catch { if firstError == nil { firstError = error } }
            }
            try await refreshJobKeyRequirements()
            if let firstError { throw firstError }
        }
    }

    func retryKeyCleanup() {
        keyCleanupPending = !KeyUse(cache: paths.cache).recover()
    }

    private func prepareLegacyMigration() async throws {
        guard configuration.hasLegacyKeys else { return }
        let vault = self.vault
        _ = try await Task.detached { try vault.read(UUID()) }.value
        var next = configuration
        _ = next.stageLegacyKeys()
        if next.versions != configuration.versions, !save(next) {
            throw FlexError("Could not save the key catalogue.")
        }
    }

    private func refreshJobKeyRequirements(for ids: Set<UUID>? = nil) async throws {
        let jobs = configuration.jobs.filter {
            $0.importedIPA == nil && $0.artifact == nil && $0.state != .finished && (ids?.contains($0.id) ?? true)
        }
        let checkedJobs = Set(jobs.map(\.id))
        let requirements = await Task.detached {
            var result: [UUID: Bool] = [:]
            for job in jobs {
                if let sources = try? Builder.sourceURLs(job.inputs) { result[job.id] = Builder.needsKey(sources) }
            }
            return result
        }.value
        var next = configuration
        var changed = false
        for index in next.jobs.indices where checkedJobs.contains(next.jobs[index].id) {
            let needsKey = requirements[next.jobs[index].id]
            if next.jobs[index].needsBuildKey != needsKey {
                next.jobs[index].needsBuildKey = needsKey
                changed = true
            }
            if needsKey == false, next.jobs[index].options.keyID != nil {
                next.jobs[index].options.keyID = nil
                next.jobs[index].approvedKeyID = nil
                changed = true
            }
        }
        if changed, !save(next) { throw FlexError("Could not save the key catalogue.") }
    }

    func renameKey(_ id: UUID, to name: String) {
        guard !busy, canWriteConfiguration,
              let index = configuration.versions.firstIndex(where: { $0.id == id && $0.removing != true }) else { return }
        do {
            var next = configuration
            let name = try Self.keyName(name)
            try checkKeyName(name, excluding: id)
            next.versions[index].name = name
            save(next)
        } catch { self.error = error.localizedDescription }
    }

    func keyUsage(_ id: UUID) -> (profiles: Int, jobs: Int) {
        let legacyPath = configuration.versions.first { $0.id == id }?.legacyPath
        return (configuration.profiles.filter { Self.referencesKey($0.options, id: id, legacyPath: legacyPath) }.count,
         configuration.jobs.filter {
             Self.referencesKey($0.options, id: id, legacyPath: legacyPath) &&
             $0.needsBuildKey != false && $0.importedIPA == nil && $0.artifact == nil && $0.state != .finished
         }.count)
    }

    private static func referencesKey(_ options: BuildOptions, id: UUID, legacyPath: String?) -> Bool {
        if let selected = options.keyID { return selected == id }
        return legacyPath == options.key
    }

    func replaceProfileKeys(_ id: UUID, with replacement: UUID) {
        guard !busy, configuration.versions.contains(where: { $0.id == replacement && $0.ready }) else { return }
        var next = configuration
        for index in next.profiles.indices where next.profiles[index].options.keyID == id {
            next.profiles[index].options.keyID = replacement
        }
        save(next)
    }

    func removeKey(_ id: UUID) async {
        await manageKeys {
            guard let index = configuration.versions.firstIndex(where: { $0.id == id }) else { return }
            let legacyPath = configuration.versions[index].legacyPath
            let referencingJobs = Set(configuration.jobs.filter {
                Self.referencesKey($0.options, id: id, legacyPath: legacyPath)
            }.map(\.id))
            try await refreshJobKeyRequirements(for: referencingJobs)
            guard canWriteConfiguration else { return }
            let usage = keyUsage(id)
            guard usage.profiles == 0, usage.jobs == 0 else {
                throw FlexError("Choose another key for the profiles and tasks using this version.")
            }
            var next = configuration
            let name = next.versions[index].name
            next.versions[index].removing = true
            if next.options.keyID == id { next.options.keyID = nil }
            for i in next.jobs.indices where next.jobs[i].options.keyID == id {
                next.jobs[i].keyVersionName = name
                next.jobs[i].options.keyID = nil
                next.jobs[i].approvedKeyID = nil
            }
            guard save(next) else { return }
            let vault = self.vault
            try await Task.detached { try vault.remove(id) }.value
            try keyImports.finish(id)
            next = configuration
            next.versions.removeAll { $0.id == id }
            save(next)
        }
    }

    private static func keyName(_ input: String) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 120, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw FlexError("Enter a valid name for the key version.")
        }
        return name
    }

    private func checkKeyName(_ name: String, excluding id: UUID) throws {
        if configuration.versions.contains(where: { $0.id != id && $0.name == name }) {
            throw FlexError("Choose a different name for this key version.")
        }
    }

    private func manageKeys(_ action: () async throws -> Void) async {
        guard !busy, canWriteConfiguration else { return }
        busy = true
        status = ""
        error = nil
        defer { busy = false }
        do { try await action() }
        catch { self.error = error.localizedDescription }
    }

    private func importKey(_ version: KeyVersion, from file: URL?, recoverExisting: Bool = false) async throws {
        let vault = self.vault
        let installed = configuration.versions.filter(\.ready).map(\.id)
        let (data, duplicate) = try await Task.detached {
            // A previous attempt may have written the item before the catalogue was saved.
            let existing = try vault.read(version.id)
            let data: Data
            if recoverExisting, let existing { data = existing }
            else if let file { data = try KeyMaterial.readFile(file) }
            else { throw FlexError("Choose a readable prod.keys file.") }
            if let existing, existing != data { throw KeychainKeyError.conflict }
            for id in installed where try vault.read(id) == data { return (data, id as UUID?) }
            return (data, nil as UUID?)
        }.value
        var next = configuration
        if let duplicate {
            next.commitKeyCatalogue()
            next.replaceKeyReferences(version.id, with: duplicate)
            if version.selectOnImport == true { next.options.keyID = duplicate }
            if let index = next.versions.firstIndex(where: { $0.id == version.id }) {
                next.versions[index].legacyPath = nil
                next.versions[index].removing = true
                guard save(next) else { return }
                // An interrupted migration can already have created this duplicate UUID.
                try await Task.detached { try vault.remove(version.id) }.value
                try keyImports.finish(version.id)
                next = configuration
                next.versions.removeAll { $0.id == version.id }
            }
            save(next)
            return
        }
        if !next.versions.contains(where: { $0.id == version.id }) {
            try checkKeyName(version.name, excluding: version.id)
            next.versions.append(version)
            guard save(next) else { return }
        }
        // v0.1.0 can still rewrite configuration.json until the first successful import.
        try keyImports.record(version)
        try await Task.detached {
            try vault.insert(data, for: version.id)
            guard try vault.read(version.id) == data else { throw KeychainKeyError.conflict }
        }.value
        next = configuration
        next.commitKeyCatalogue()
        guard let index = next.versions.firstIndex(where: { $0.id == version.id }) else { return }
        next.versions[index].legacyPath = nil
        next.versions[index].importedAt = Date()
        if version.selectOnImport == true { next.options.keyID = version.id }
        next.versions[index].selectOnImport = nil
        if save(next) { try keyImports.finish(version.id) }
    }

    func saveProfile(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var next = configuration
        if let index = next.profiles.firstIndex(where: { $0.name == name }) {
            let id = next.profiles[index].id
            next.profiles[index] = Profile(id: id, name: name, options: options)
        } else {
            next.profiles.append(Profile(name: name, options: options))
        }
        save(next)
    }

    func deleteProfile(_ profile: Profile) {
        var next = configuration
        next.profiles.removeAll { $0.id == profile.id }
        save(next)
    }

    func logURL(_ job: Job) -> URL { paths.logs.appendingPathComponent("\(job.id).log") }
    func dismissError() { error = nil }
    func warnQuit() { error = "Wait for the current operation to finish before quitting." }

    private func operate(_ message: String, perform: @escaping @MainActor (CommandSession, UUID) async throws -> Void) {
        guard !busy else { return }
        let token = UUID()
        let session = CommandSession()
        busy = true
        status = message
        progress = nil
        queueOutcome = nil
        error = nil
        generation = token
        self.session = session
        Task {
            do {
                try await perform(session, token)
            } catch is CancellationError {
                status = "Cancelled"
            } catch {
                self.error = error.localizedDescription
                status = "Failed"
            }
            generation = nil
            self.session = nil
            activeJob = nil
            progress = nil
            busy = false
            queueRunning = false
        }
    }

    private func show(_ message: String, token: UUID) {
        guard generation == token else { return }
        status = message
        progress = nil
    }

    func install(_ revision: Revision) {
        guard canWriteConfiguration else { return }
        operate("Checking revision") { session, token in
            let log = try LineLog(self.engineLog)
            log.append("\(Date()) \(revision.sha)")
            self.engine = try await self.manager.install(revision, using: session, status: { value in
                DispatchQueue.main.async { self.show(value, token: token) }
            }, log: log.append)
            self.status = "Engine ready"
        }
    }

    func checkUpdates() {
        operate("Checking GitHub") { session, _ in
            self.revisions = try await self.manager.recent(session)
            self.status = "Revisions loaded"
        }
    }

    func refreshDevices() {
        operate("Looking for devices") { session, _ in
            self.devices = try await self.builder.devices(session)
            self.devicesScanned = true
            if let simulators = try? await Destinations.simulators(using: session) {
                self.simulators = simulators
                self.simulatorsScanned = true
            }
            self.status = self.devices.isEmpty ? "No connected device" : "Devices refreshed"
        }
    }

    func detectTeams() {
        operate("Finding Apple teams") { session, _ in
            self.teams = Array(Set(try await AppleIdentity.available(using: session).map(\.team))).sorted()
            if self.options.team.isEmpty, self.teams.count == 1, let team = self.teams.first {
                var options = self.options
                options.team = team
                self.updateOptions(options)
            }
            self.status = self.teams.isEmpty ? "No local Apple Development identity" : ""
        }
    }

    func detectTeamsOnLaunch() {
        guard !environmentChecked else { return }
        environmentChecked = true
        detectTeams()
    }

    func inspectIPA(_ url: URL) {
        guard !busy else { return }
        ipaPreview = nil
        ipaSource = url
        operate("Checking IPA") { session, _ in
            self.ipaPreview = try await self.builder.inspectImport(url, using: session)
            self.status = "IPA analyzed"
        }
    }

    func addImport(profile: URL?) -> Bool {
        guard canWriteConfiguration, !busy, let url = ipaSource, let info = ipaPreview else { return false }
        guard let device = options.device else {
            error = "Choose a physical iPhone or iPad."
            return false
        }
        let xcodeArchive = url.pathExtension.lowercased() == "xcarchive"
        if profile == nil, !xcodeArchive, !info.hasProfile {
            error = "Choose a provisioning profile to sign this IPA."
            return false
        }
        var settings = BuildOptions(platform: .mobile, destination: options.destination, team: "", device: device)
        settings.team = profile == nil && !xcodeArchive ? "" : options.team.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard (profile == nil && !xcodeArchive) || settings.team.range(of: #"^[A-Z0-9]{10}$"#, options: .regularExpression) != nil else {
            error = "Enter the 10-character Apple development Team ID from Xcode."
            return false
        }
        var directory: ObjCBool = false
        let fm = FileManager.default
        guard !settings.destination.isEmpty,
              fm.fileExists(atPath: settings.destination, isDirectory: &directory), directory.boolValue,
              fm.isWritableFile(atPath: settings.destination) else {
            error = "Choose a writable export folder."
            return false
        }
        let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        let stem = String(info.name.components(separatedBy: forbidden).joined(separator: " ").prefix(100))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = stem.isEmpty || stem == "." || stem == ".." ? "IPA" : stem
        var job = Job(id: UUID(), name: name, inputs: [url.path], options: settings,
                      revision: .recommended, state: .waiting)
        job.importedIPA = IPARequest(identifier: info.identifier, profile: profile?.path, digest: info.digest, unpackedSize: info.unpackedSize)
        var next = configuration
        next.jobs.append(job)
        save(next)
        guard canWriteConfiguration else { return false }
        operate("Checking IPA") { session, token in
            await self.run(job, session: session, token: token)
            var outcome = QueueOutcome()
            outcome.include(self.configuration.jobs.first { $0.id == job.id })
            self.finishQueue(outcome, session: session)
        }
        return true
    }

    func addJob(name: String, inputs: [URL]) -> Bool {
        guard canWriteConfiguration else { return false }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != "..", name.utf8.count <= 180,
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters)) == nil else {
            error = "Enter a valid name for the game."
            return false
        }
        guard let active = engine.active else {
            error = "Install NxNative before preparing a game."
            return false
        }
        do {
            var options = self.options
            options.team = options.team.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            options.bundleIdentifier = options.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
            if options.platform == .mac { options.device = nil }
            let files = inputs.map(\.path)
            let sources = try Builder.validate(inputs: files, options: options)
            if Builder.needsKey(sources) {
                guard configuration.versions.contains(where: { $0.id == options.keyID && $0.ready }) else {
                    throw FlexError("Import the selected key version before building.")
                }
            } else {
                options.keyID = nil
                options.key = ""
            }
            var next = configuration
            next.jobs.append(Job(id: UUID(), name: name, inputs: files, options: options,
                                 revision: active, state: .waiting, needsBuildKey: Builder.needsKey(sources)))
            save(next)
            return canWriteConfiguration
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func removeJob(_ id: UUID, discardMissingExport: Bool = false) {
        guard canWriteConfiguration, activeJob != id, let job = configuration.jobs.first(where: { $0.id == id }) else { return }
        let journal = ExportJournal(paths: paths)
        if discardMissingExport {
            operate("Removing queue task") { session, _ in
                self.activeJob = id
                try await Task.detached(priority: .userInitiated) {
                    try journal.detachUnresolvedExport(job, using: session)
                }.value
                self.forgetJob(id)
                self.deferredExports = journal.deferredExports()
                if self.canWriteConfiguration { self.status = "Queue task removed" }
            }
            return
        }
        if job.artifact != nil { journal.acknowledge(job) }
        do {
            guard !journal.hasPendingExport(job) else {
                throw FlexError("Recover the pending export before removing this job.")
            }
            try journal.clearAttempt(job)
            forgetJob(id)
        } catch { self.error = error.localizedDescription }
    }

    private func forgetJob(_ id: UUID) {
        var next = configuration
        next.jobs.removeAll { $0.id == id }
        save(next)
    }

    func recoverDeferredExport(_ id: UUID, at directory: URL? = nil) {
        guard canWriteConfiguration, deferredExports.contains(where: { $0.id == id }) else { return }
        let journal = ExportJournal(paths: paths)
        operate("Recovering export") { session, _ in
            self.recoveredExport = try await Task.detached(priority: .userInitiated) {
                try journal.recoverDeferred(id, at: directory, using: session)
            }.value
            self.deferredExports = journal.deferredExports()
            self.status = "Export recovered"
        }
    }

    func forgetDeferredExport(_ id: UUID) {
        guard canWriteConfiguration, !busy, deferredExports.contains(where: { $0.id == id }) else { return }
        let journal = ExportJournal(paths: paths)
        do {
            try journal.forgetDeferred(id)
            deferredExports = journal.deferredExports()
            dismissError()
        } catch { self.error = error.localizedDescription }
    }

    func hasUnresolvedExport(_ job: Job) -> Bool { ExportJournal(paths: paths).hasUnresolvedExport(job) }

    func retry(_ id: UUID) {
        setJob(id) {
            guard [.failed, .cancelled, .interrupted].contains($0.state) else { return }
            $0.state = .waiting
            $0.detail = nil
        }
    }

    func replaceJobKey(_ id: UUID, with keyID: UUID) {
        guard !busy, configuration.versions.contains(where: { $0.id == keyID && $0.ready }) else { return }
        setJob(id) {
            guard $0.canChooseBuildKey else { return }
            $0.options.keyID = keyID
            $0.approvedKeyID = nil
            $0.detail = nil
            $0.state = .waiting
        }
    }

    func isKeyRevisionApproved(_ job: Job) -> Bool {
        job.revision.sha == Revision.recommended.sha || (job.options.keyID != nil && job.approvedKeyID == job.options.keyID)
    }

    func approveKeyRevision(_ job: Job) {
        guard !busy, Revision.valid(job.revision.sha) else { return }
        setJob(job.id) {
            guard $0.options.keyID == job.options.keyID else { return }
            $0.approvedKeyID = job.options.keyID
        }
    }

    private func setJob(_ id: UUID, update: (inout Job) -> Void) {
        guard let index = configuration.jobs.firstIndex(where: { $0.id == id }) else { return }
        var next = configuration
        update(&next.jobs[index])
        save(next)
    }

    func startQueue() {
        guard canWriteConfiguration, !busy, configuration.jobs.contains(where: { $0.state == .waiting }) else { return }
        queueRunning = true
        operate("Checking build tools") { session, token in
            var outcome = QueueOutcome()
            while !session.cancelled, self.canWriteConfiguration,
                  let job = self.configuration.jobs.first(where: { $0.state == .waiting }) {
                await self.run(job, session: session, token: token)
                outcome.include(self.configuration.jobs.first { $0.id == job.id })
            }
            self.finishQueue(outcome, session: session)
        }
    }

    private func finishQueue(_ outcome: QueueOutcome, session: CommandSession) {
        queueOutcome = session.cancelled ? nil : outcome
        status = session.cancelled ? "Cancelled" : "Queue finished"
    }

    private func run(_ job: Job, session: CommandSession, token: UUID) async {
        activeJob = job.id
        setJob(job.id) { $0.state = .running }
        guard canWriteConfiguration else { return }
        do {
            let log = try LineLog(logURL(job))
            log.append("\(Date()) \(job.name) \(job.revision.sha)")
            let journal = ExportJournal(paths: paths)
            let recovered = try await Task.detached(priority: .userInitiated) {
                try journal.recover(job, using: session)
            }.value
            if let artifact = recovered {
                try recordExport(artifact, proof: try journal.proof(for: job), for: job)
                journal.acknowledge(job)
                try? journal.clearAttempt(job)
                setJob(job.id) {
                    $0.state = .finished
                    $0.installed = job.options.device == nil ? nil : false
                }
                activeJob = nil
                return
            }
            let onStatus: (String) -> Void = { value in
                DispatchQueue.main.async {
                    if self.activeJob == job.id { self.show(value, token: token) }
                }
            }
            let onPublish: (URL, ArtifactProof?) async throws -> Void = { artifact, proof in
                try self.recordExport(artifact, proof: proof, for: job)
            }
            let onLine: (String) -> Void = { line in
                log.append(line)
                guard line.first == "{",
                      let event = try? JSONDecoder().decode(BuildProgress.self, from: Data(line.utf8)),
                      ["stage", "step", "progress", "stage_end"].contains(event.ev) else { return }
                DispatchQueue.main.async {
                    guard self.generation == token, self.activeJob == job.id else { return }
                    self.progress = event
                }
            }
            let result: BuildResult
            if let request = job.importedIPA {
                result = try await builder.importIPA(job, request: request, session: session,
                                                     status: onStatus, didPublish: onPublish, line: onLine)
            } else {
                try await refreshJobKeyRequirements(for: [job.id])
                guard let current = configuration.jobs.first(where: { $0.id == job.id }) else { return }
                result = try await builder.build(current, session: session,
                                                 keyEngineApproved: isKeyRevisionApproved(current),
                                                 status: onStatus, didPublish: onPublish, line: onLine)
            }
            setJob(job.id) {
                $0.state = .finished
                $0.artifact = result.artifact.path
                $0.installed = result.installed
                if result.installed == true { $0.installedDevice = job.options.device }
                $0.detail = result.installationError
            }
        } catch {
            retryKeyCleanup()
            setJob(job.id) {
                $0.state = $0.artifact != nil ? .finished : (session.cancelled ? .cancelled : .failed)
                $0.detail = keyCleanupPending || !session.cancelled ? error.localizedDescription : nil
            }
        }
        activeJob = nil
        progress = nil
    }

    private func recordExport(_ artifact: URL, proof: ArtifactProof?, for job: Job) throws {
        setJob(job.id) {
            $0.artifact = artifact.path
            $0.artifactProof = proof
            $0.installed = job.options.device == nil ? nil : false
        }
        guard canWriteConfiguration else { throw FlexError("The export is safe, but the queue could not be saved.") }
    }

    func installExport(_ job: Job, on device: Device) {
        guard canWriteConfiguration, let artifact = job.artifact else { return }
        operate("Installing on device") { session, _ in
            let log = try LineLog(self.logURL(job))
            self.activeJob = job.id
            self.setJob(job.id) { $0.state = .running; $0.detail = nil }
            guard self.canWriteConfiguration else { return }
            do {
                try await self.builder.reinstall(job, artifact: URL(fileURLWithPath: artifact),
                                                 device: device, using: session, line: log.append)
                self.setJob(job.id) { $0.state = .finished; $0.installed = true; $0.installedDevice = device; $0.detail = nil }
                self.status = "Installed on device"
            } catch {
                log.append(error.localizedDescription)
                let summary = Builder.installationFailure(error)
                self.setJob(job.id) {
                    $0.state = .finished
                    if $0.installed != true { $0.installed = false }
                    $0.detail = summary
                }
                throw FlexError(summary)
            }
        }
    }

    func stop() { session?.cancel() }

    func showInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
