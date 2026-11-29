import Foundation

private struct FileIdentity: Codable, Equatable {
    let volume: String
    let inode: UInt64
    let size: UInt64
    let created: Date?

    init(_ url: URL) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let volume = attrs[.systemNumber] as? NSNumber,
              let inode = attrs[.systemFileNumber] as? NSNumber,
              let size = attrs[.size] as? NSNumber else {
            throw FlexError("Could not identify the export on disk.")
        }
        let stableVolume = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        self.volume = stableVolume ?? String(volume.uint64Value)
        self.inode = inode.uint64Value
        self.size = size.uint64Value
        self.created = attrs[.creationDate] as? Date
    }

    func matchesDirectory(_ url: URL) -> Bool {
        guard let other = try? FileIdentity(url) else { return false }
        return volume == other.volume && inode == other.inode && created == other.created
    }
}

struct ArtifactProof: Codable, Equatable {
    let identifier: String
    let sha256: String
}

struct DeferredExport: Identifiable, Equatable {
    let id: UUID
    let name: String
}

struct ExportJournal {
    private struct Attempt: Codable {
        let id: UUID
        let directoryIdentity: FileIdentity?
    }

    private struct DeferredAttempt: Codable {
        let staging: URL
        let directoryIdentity: FileIdentity?
        var possibleExport: Receipt?
    }
    private struct Receipt: Codable {
        let source: URL
        var destination: URL
        let identity: FileIdentity
        var proof: ArtifactProof?
    }

    let paths: FlexPaths
    private let fm = FileManager.default

    private func attemptURL(_ job: Job) -> URL {
        paths.support.appendingPathComponent("Attempts/\(job.id.uuidString).json")
    }

    private func folders(_ id: UUID, job: Job) -> (root: URL, staging: URL) {
        (paths.cache.appendingPathComponent("Jobs/\(id.uuidString)", isDirectory: true),
         URL(fileURLWithPath: job.options.destination, isDirectory: true)
            .appendingPathComponent(".NXNativeFlex-\(id.uuidString)", isDirectory: true))
    }

    func hasPendingExport(_ job: Job) -> Bool { fm.fileExists(atPath: receiptURL(job).path) }

    func begin(_ job: Job) throws -> (root: URL, staging: URL) {
        try clearAttempt(job)
        let directory = URL(fileURLWithPath: job.options.destination, isDirectory: true)
        let request = try Attempt(id: UUID(), directoryIdentity: FileIdentity(directory))
        let url = attemptURL(job)
        let (root, staging) = folders(request.id, job: job)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard !fm.fileExists(atPath: root.path), !fm.fileExists(atPath: staging.path) else {
            throw FlexError("Could not reserve a private work folder.")
        }
        try JSONEncoder().encode(request).write(to: url, options: .atomic)
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch {
            try? fm.removeItem(at: url)
            throw error
        }
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        } catch {
            try? fm.removeItem(at: root)
            try? fm.removeItem(at: url)
            throw error
        }
        return (root, staging)
    }

    func clearAttempt(_ job: Job) throws {
        let record = attemptURL(job)
        guard fm.fileExists(atPath: record.path) else { return }
        let attempt = try JSONDecoder().decode(Attempt.self, from: Data(contentsOf: record))
        let (root, staging) = folders(attempt.id, job: job)
        if fm.fileExists(atPath: root.path) { try removeOwnedFolder(root) }
        if canClean(staging, for: job) {
            guard destinationAvailable(staging.deletingLastPathComponent(), identity: attempt.directoryIdentity) else {
                throw FlexError("Reconnect the export volume to recover the job.")
            }
            if fm.fileExists(atPath: staging.path) { try removeOwnedFolder(staging) }
            try fm.removeItem(at: record)
        }
    }

    private func removeOwnedFolder(_ folder: URL) throws {
        let values = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw FlexError("A private work folder was replaced.")
        }
        try fm.removeItem(at: folder)
    }

    func beginReinstall() throws -> URL {
        let parent = paths.cache.appendingPathComponent("Reinstall", isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let root = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    // This cache namespace contains only private reinstall copies, including those in builds before journaling.
    func clearReinstalls() throws {
        let parent = paths.cache.appendingPathComponent("Reinstall", isDirectory: true)
        guard fm.fileExists(atPath: parent.path) else { return }
        let values = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else {
            throw FlexError("A private work folder was replaced.")
        }
        for root in try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
            where UUID(uuidString: root.lastPathComponent) != nil {
            try removeOwnedFolder(root)
        }
    }

    private var deferredDirectory: URL { paths.support.appendingPathComponent("DeferredCleanup", isDirectory: true) }

    private func destinationAvailable(_ url: URL, identity: FileIdentity?) -> Bool {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              fm.isReadableFile(atPath: url.path) else { return false }
        return identity?.matchesDirectory(url) ?? true
    }

    func hasUnresolvedExport(_ job: Job) -> Bool {
        if hasPendingExport(job) { return true }
        guard let attempt = try? JSONDecoder().decode(Attempt.self, from: Data(contentsOf: attemptURL(job))) else { return false }
        let destination = URL(fileURLWithPath: job.options.destination, isDirectory: true)
        return !destinationAvailable(destination, identity: attempt.directoryIdentity)
    }

    func detachUnresolvedExport(_ job: Job, using session: CommandSession = CommandSession()) throws {
        if session.cancelled { throw CancellationError() }
        let receipt = try load(job)
        let record = attemptURL(job)
        let attempt = fm.fileExists(atPath: record.path) ?
            try JSONDecoder().decode(Attempt.self, from: Data(contentsOf: record)) : nil
        let destination = URL(fileURLWithPath: job.options.destination, isDirectory: true)
        let available = destinationAvailable(destination, identity: attempt?.directoryIdentity)
        if receipt == nil, available {
            try clearAttempt(job)
            return
        }
        guard let staging = attempt.map({ folders($0.id, job: job).staging })
            ?? receipt?.source.deletingLastPathComponent() else { return }
        var altered = false
        if available, let receipt, let proof = receipt.proof,
           let candidate = [receipt.destination, receipt.source].first(where: {
               (try? FileIdentity($0)) == receipt.identity
           }), let digest = try? MobileExport.digest(candidate, using: session) {
            altered = digest != proof.sha256
        }
        if session.cancelled { throw CancellationError() }
        // A changed file stays in place, including when it is still inside staging.
        if !altered {
            try saveDeferred(DeferredAttempt(staging: staging, directoryIdentity: attempt?.directoryIdentity,
                                             possibleExport: receipt), id: job.id)
        }
        if let attempt {
            let root = folders(attempt.id, job: job).root
            if fm.fileExists(atPath: root.path) { try removeOwnedFolder(root) }
            try fm.removeItem(at: record)
        }
        if receipt != nil { try fm.removeItem(at: receiptURL(job)) }
    }

    private func deferredURL(_ id: UUID) -> URL {
        deferredDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    private func saveDeferred(_ deferred: DeferredAttempt, id: UUID) throws {
        try fm.createDirectory(at: deferredDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(deferred).write(to: deferredURL(id), options: .atomic)
    }

    func deferredExports() -> [DeferredExport] {
        let files = (try? fm.contentsOfDirectory(at: deferredDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            guard file.pathExtension == "json", let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  let deferred = try? JSONDecoder().decode(DeferredAttempt.self, from: Data(contentsOf: file)),
                  let receipt = deferred.possibleExport else { return nil }
            return DeferredExport(id: id, name: receipt.destination.lastPathComponent)
        }.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
    }

    func forgetDeferred(_ id: UUID) throws {
        let file = deferredURL(id)
        let deferred = try JSONDecoder().decode(DeferredAttempt.self, from: Data(contentsOf: file))
        guard deferred.possibleExport != nil else { throw FlexError("The saved export is unavailable.") }
        try fm.removeItem(at: file)
    }

    func recoverDeferred(_ id: UUID, at selectedDirectory: URL? = nil, using session: CommandSession) throws -> URL {
        let file = deferredURL(id)
        let deferred = try JSONDecoder().decode(DeferredAttempt.self, from: Data(contentsOf: file))
        guard let receipt = deferred.possibleExport else { throw FlexError("The saved export is unavailable.") }
        let previousDirectory = deferred.staging.deletingLastPathComponent().standardizedFileURL
        guard receipt.source.deletingLastPathComponent().standardizedFileURL.path == deferred.staging.standardizedFileURL.path,
              receipt.destination.deletingLastPathComponent().standardizedFileURL.path == previousDirectory.path else {
            throw FlexError("Invalid pending export location.")
        }
        let directory = (selectedDirectory ?? previousDirectory).standardizedFileURL
        guard destinationAvailable(directory, identity: deferred.directoryIdentity) else {
            if selectedDirectory != nil {
                throw FlexError("Choose the original export folder on the reconnected volume.")
            }
            throw FlexError("Reconnect the export volume to recover the job.")
        }
        let staging = directory.appendingPathComponent(deferred.staging.lastPathComponent, isDirectory: true)
        let relocated = Receipt(
            source: staging.appendingPathComponent(receipt.source.lastPathComponent),
            destination: directory.appendingPathComponent(receipt.destination.lastPathComponent),
            identity: receipt.identity, proof: receipt.proof)
        let recovered = try recover(relocated, in: directory, using: session) { update in
            try saveDeferred(DeferredAttempt(staging: staging, directoryIdentity: deferred.directoryIdentity,
                                             possibleExport: update), id: id)
        }
        removeEmptyStaging(staging)
        try fm.removeItem(at: file)
        return recovered
    }

    func clearDeferredAttempts() throws {
        guard fm.fileExists(atPath: deferredDirectory.path) else { return }
        for file in try fm.contentsOfDirectory(at: deferredDirectory, includingPropertiesForKeys: nil)
            where file.pathExtension == "json" {
            let record = try JSONDecoder().decode(DeferredAttempt.self, from: Data(contentsOf: file))
            // Keep recoverable output and historical folders without a verified volume identity.
            guard record.possibleExport == nil, let identity = record.directoryIdentity,
                  identity.matchesDirectory(record.staging.deletingLastPathComponent()) else { continue }
            if fm.fileExists(atPath: record.staging.path) { try removeOwnedFolder(record.staging) }
            try fm.removeItem(at: file)
        }
    }

    func proof(for job: Job) throws -> ArtifactProof? { try load(job)?.proof }

    private func receiptURL(_ job: Job) -> URL {
        paths.support.appendingPathComponent("Exports/\(job.id.uuidString).json")
    }

    private func save(_ receipt: Receipt, for job: Job) throws {
        let url = receiptURL(job)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(receipt).write(to: url, options: .atomic)
    }

    func canClean(_ staging: URL, for job: Job) -> Bool {
        let url = receiptURL(job)
        guard fm.fileExists(atPath: url.path) else { return true }
        guard let receipt = try? load(job) else { return false }
        return receipt.source.deletingLastPathComponent().standardizedFileURL.path != staging.standardizedFileURL.path
    }

    private func load(_ job: Job) throws -> Receipt? {
        let url = receiptURL(job)
        guard fm.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: url))
    }

    func recover(_ job: Job, using session: CommandSession = CommandSession()) throws -> URL? {
        guard let receipt = try load(job) else { return nil }
        let directory = URL(fileURLWithPath: job.options.destination, isDirectory: true).standardizedFileURL
        guard destinationAvailable(directory, identity: nil) else {
            throw FlexError("Reconnect the export volume to recover the job.")
        }
        return try recover(receipt, in: directory, using: session) { try save($0, for: job) }
    }

    private func recover(_ receipt: Receipt, in directory: URL, using session: CommandSession,
                         record: (Receipt) throws -> Void) throws -> URL {
        let staging = receipt.source.deletingLastPathComponent()
        guard receipt.destination.deletingLastPathComponent().standardizedFileURL.path == directory.path,
              staging.deletingLastPathComponent().standardizedFileURL.path == directory.path,
              staging.lastPathComponent.hasPrefix(".NXNativeFlex-") else {
            throw FlexError("Invalid pending export location.")
        }
        if (try? FileIdentity(receipt.destination)) == receipt.identity {
            try verifyProof(receipt.proof, at: receipt.destination, using: session)
            return receipt.destination
        }
        guard (try? FileIdentity(receipt.source)) == receipt.identity else {
            throw FlexError("The saved export is unavailable.")
        }
        try verifyProof(receipt.proof, at: receipt.source, using: session)
        if session.cancelled { throw CancellationError() }
        return try move(receipt, record: record)
    }

    private func verifyProof(_ proof: ArtifactProof?, at url: URL, using session: CommandSession) throws {
        if let proof, try MobileExport.digest(url, using: session) != proof.sha256 {
            throw FlexError("The IPA differs from the export saved in this job.")
        }
    }

    func publish(_ source: URL, for job: Job, proof: ArtifactProof? = nil) throws -> URL {
        let destination = URL(fileURLWithPath: job.options.destination, isDirectory: true)
            .appendingPathComponent(source.lastPathComponent)
        let receipt = Receipt(source: source, destination: destination, identity: try FileIdentity(source), proof: proof)
        return try move(receipt) { try save($0, for: job) }
    }

    func acknowledge(_ job: Job) {
        guard let receipt = try? load(job), (try? FileIdentity(receipt.destination)) == receipt.identity else { return }
        removeEmptyStaging(receipt.source.deletingLastPathComponent())
        try? fm.removeItem(at: receiptURL(job))
    }

    private func removeEmptyStaging(_ staging: URL) {
        if (try? fm.contentsOfDirectory(atPath: staging.path).isEmpty) == true {
            try? fm.removeItem(at: staging)
        }
    }

    private func move(_ original: Receipt, record: (Receipt) throws -> Void) throws -> URL {
        var receipt = original
        let parent = receipt.destination.deletingLastPathComponent()
        let name = receipt.source.deletingPathExtension().lastPathComponent
        var number = 1
        while true {
            let stem = number == 1 ? name : "\(name) \(number)"
            receipt.destination = parent.appendingPathComponent(stem).appendingPathExtension(receipt.source.pathExtension)
            try record(receipt)
            do {
                try fm.moveItem(at: receipt.source, to: receipt.destination)
                return receipt.destination
            } catch let error as NSError where error.domain == NSCocoaErrorDomain
                    && error.code == NSFileWriteFileExistsError {
                number += 1
            }
        }
    }
}
