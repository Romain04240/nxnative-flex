import Foundation

enum Platform: String, Codable, CaseIterable, Identifiable {
    case mac = "Mac"
    case mobile = "iPhone / iPad"
    var id: Self { self }
}

enum GameLanguage: String, Codable, CaseIterable, Identifiable {
    case french = "fr"
    case english = "en-US"
    case italian = "it"
    case spanish = "es"
    case portuguese = "pt"
    case german = "de"
    var id: Self { self }
    var label: String {
        switch self {
        case .french: "Français"
        case .english: "English"
        case .italian: "Italiano"
        case .spanish: "Español"
        case .portuguese: "Português"
        case .german: "Deutsch"
        }
    }
}

struct Device: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    var udid: String?
    var online: Bool?

    static func == (lhs: Device, rhs: Device) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct BuildOptions: Codable, Equatable {
    var platform: Platform = .mobile
    var language: GameLanguage = .french
    var destination = ""
    var key = ""
    var team = ""
    var showFPS = false
    var motion = true
    var renderScale: Double?
    var device: Device?
    var bundleIdentifier: String?
    var advanced: [String: String]?
    var gpu: String?
    var prebake: Bool?
    var seenShaders: Bool?
    var keyID: UUID?
}

enum JobState: String, Codable {
    case waiting = "Waiting"
    case running = "Running"
    case finished = "Finished"
    case failed = "Failed"
    case cancelled = "Cancelled"
    case interrupted = "Interrupted"
}

struct Job: Codable, Identifiable {
    let id: UUID
    let name: String
    let inputs: [String]
    var options: BuildOptions
    let revision: Revision
    var state: JobState
    var artifact: String?
    var detail: String?
    var installed: Bool?
    var installedDevice: Device?
    var artifactProof: ArtifactProof?
    var importedIPA: IPARequest?
    var keyVersionName: String?
    var needsBuildKey: Bool?
    var approvedKeyID: UUID?

    var canChooseBuildKey: Bool {
        importedIPA == nil && artifact == nil && state != .finished && state != .running
    }
}

struct Profile: Codable, Identifiable {
    var id = UUID()
    let name: String
    var options: BuildOptions
}

struct Configuration: Codable {
    var options = BuildOptions()
    // Older releases require this field. Omit it after conversion so they cannot overwrite the catalogue.
    var keys: [String]? = []
    var jobs: [Job] = []
    var profiles: [Profile] = []
    var keyVersions: [KeyVersion]?

    var hasLegacyKeys: Bool {
        ((keys ?? []) + [options.key] + profiles.map(\.options.key) + jobs.map(\.options.key))
            .contains { !$0.isEmpty }
    }

    var versions: [KeyVersion] {
        get { keyVersions ?? [] }
        set { keyVersions = newValue }
    }

    mutating func stageLegacyKeys() -> [String: UUID] {
        let paths = (keys ?? []) + [options.key] + profiles.map(\.options.key) + jobs.map(\.options.key)
        var versions = self.versions
        var byPath: [String: UUID] = [:]
        for version in versions {
            if let path = version.legacyPath { byPath[path] = version.id }
        }
        var names = Set(versions.map(\.name))
        for path in paths where !path.isEmpty && byPath[path] == nil {
            let base = URL(fileURLWithPath: path).lastPathComponent
            var name = base
            var number = 2
            while !names.insert(name).inserted {
                name = "\(base) (\(number))"
                number += 1
            }
            let version = KeyVersion(name: name, legacyPath: path)
            versions.append(version)
            byPath[path] = version.id
        }
        self.versions = versions
        return byPath
    }

    mutating func commitKeyCatalogue() {
        let byPath = stageLegacyKeys()
        func convert(_ options: inout BuildOptions) {
            options.keyID = options.keyID ?? byPath[options.key]
            options.key = ""
        }
        convert(&options)
        for index in profiles.indices { convert(&profiles[index].options) }
        for index in jobs.indices { convert(&jobs[index].options) }
        keys = nil
    }

    mutating func replaceKeyReferences(_ id: UUID, with replacement: UUID) {
        if options.keyID == id { options.keyID = replacement }
        for index in profiles.indices where profiles[index].options.keyID == id {
            profiles[index].options.keyID = replacement
        }
        for index in jobs.indices where jobs[index].options.keyID == id {
            jobs[index].options.keyID = replacement
        }
    }
}

struct BuildProgress: Codable {
    let ev: String
    let name: String?
    let k: Int?
    let n: Int?
    let step: String?
    let frac: Double?
    let eta: Double?
}

struct BuildResult {
    let artifact: URL
    let installed: Bool?
    let installationError: String?
}

struct Builder {
    let paths: FlexPaths
    let vault: any KeyVault
    private let fm = FileManager.default
    static let packages: Set<String> = ["nsp", "xci", "nsz", "xcz", "nup"]

    init(paths: FlexPaths, vault: any KeyVault = KeychainKeys()) {
        self.paths = paths
        self.vault = vault
    }

    static func needsKey(_ sources: [URL]) -> Bool {
        sources.contains { packages.contains($0.pathExtension.lowercased()) && $0.pathExtension.lowercased() != "nup" }
    }

    @discardableResult
    static func validate(inputs: [String], options: BuildOptions) throws -> [URL] {
        let fm = FileManager.default
        let sources = try sourceURLs(inputs)
        if needsKey(sources), options.keyID == nil {
            throw FlexError("Choose a key version in Keys before building.")
        }
        var destinationDirectory: ObjCBool = false
        guard !options.destination.isEmpty,
              fm.fileExists(atPath: options.destination, isDirectory: &destinationDirectory),
              destinationDirectory.boolValue, fm.isWritableFile(atPath: options.destination) else {
            throw FlexError("Choose a writable export folder.")
        }
        if let identifier = options.bundleIdentifier, options.platform == .mobile {
            _ = try MobileExport.bundleIdentifier(identifier, team: options.team, title: "0000000000000000")
        }
        if options.platform == .mobile,
           options.team.range(of: #"^[A-Z0-9]{10}$"#, options: .regularExpression) == nil {
            throw FlexError("Enter the 10-character Apple development Team ID from Xcode.")
        }
        return sources
    }

    func verifyTools(_ platform: Platform, _ session: CommandSession) async throws {
        #if !arch(arm64)
        throw FlexError("NxNative requires an Apple silicon Mac.")
        #endif
        let executable = "/usr/bin/xcrun"
        _ = try await session.run("/usr/bin/xcodebuild", ["-version"])
        _ = try await session.run(executable, ["--find", "metal"])
        if platform == .mobile {
            _ = try await session.run(executable, ["--sdk", "iphoneos", "--show-sdk-path"])
            _ = try await session.run("/usr/bin/which", ["xcodegen"])
        }
        for tool in ["zstd", "glslangValidator"] {
            _ = try await session.run("/usr/bin/which", [tool])
        }
    }

    func devices(_ session: CommandSession) async throws -> [Device] {
        try fm.createDirectory(at: paths.cache, withIntermediateDirectories: true)
        let file = paths.cache.appendingPathComponent("devices-\(UUID().uuidString).json")
        defer { try? fm.removeItem(at: file) }
        _ = try await session.run("/usr/bin/xcrun", ["devicectl", "list", "devices", "--timeout", "12",
                                                    "--json-output", file.path])
        return try Destinations.physical(from: Data(contentsOf: file))
    }

    func build(
        _ job: Job, session: CommandSession, keyEngineApproved: Bool = false, status: @escaping (String) -> Void,
        didPublish: @escaping (URL, ArtifactProof?) async throws -> Void, line: @escaping (String) -> Void
    ) async throws -> BuildResult {
        let sources = try Self.validate(inputs: job.inputs, options: job.options)
        let keyID = Self.needsKey(sources) ? job.options.keyID : nil
        let engine = paths.checkout(job.revision.sha)
        let python = paths.python(job.revision.sha)
        guard Revision.valid(job.revision.sha), fm.isExecutableFile(atPath: python.path) else {
            throw FlexError("Install the NxNative revision pinned to this job.")
        }
        let script = engine.appendingPathComponent("scripts/build_ipa_from_nsp.py")
        if keyID != nil {
            guard keyEngineApproved || job.revision.sha == Revision.recommended.sha else {
                throw FlexError("Approve key access for this NxNative revision from the queue.")
            }
            try await Engine(paths: paths).verifyCheckout(job.revision, using: session)
            do {
                _ = try await session.run("/usr/bin/git", ["diff", "--quiet", "HEAD", "--"], directory: engine)
            } catch {
                if session.cancelled { throw CancellationError() }
                throw FlexError("Restore the approved NxNative checkout before building with a key.")
            }
            let help = try await session.run(python.path, [script.path, "--help"], directory: engine)
            guard help.contains("--keys") else { throw FlexError("This NxNative revision does not support managed keys.") }
        }
        status("Checking build tools")
        try await verifyTools(job.options.platform, session)

        let device = try await resolveDevice(job.options.device, using: session)
        let destination = URL(fileURLWithPath: job.options.destination, isDirectory: true)
        let journal = ExportJournal(paths: paths)
        let (root, staging) = try journal.begin(job)
        let work = root.appendingPathComponent("Work")
        defer {
            let fullLogs = work.appendingPathComponent("logs")
            let lastLogs = paths.logs.appendingPathComponent("\(job.id)-engine")
            if keyID == nil, fm.fileExists(atPath: fullLogs.path) {
                try? fm.createDirectory(at: paths.logs, withIntermediateDirectories: true)
                try? fm.removeItem(at: lastLogs)
                try? fm.moveItem(at: fullLogs, to: lastLogs)
            }
            try? journal.clearAttempt(job)
        }
        try await checkSpace(sources, work: root, export: destination, using: session)
        let input = try await stageInputs(sources, root: root, using: session)
        if job.options.platform == .mac {
            let link = staging.appendingPathComponent("link-check")
            try fm.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/dev/null"))
            try fm.removeItem(at: link)
        }

        let suffix = job.options.platform == .mobile ? "ipa" : "app"
        let stagedProduct = staging.appendingPathComponent(job.name).appendingPathExtension(suffix)
        var args = [
            script.path, input.path,
            "--work-dir", work.path, "--romfs", "bundle", "--progress", "json",
            "--app-name", job.name, "--language", job.options.language.rawValue,
            job.options.showFPS ? "--show-fps" : "--no-show-fps",
            job.options.motion ? "--motion" : "--no-motion"
        ]
        var overrides: [String] = []
        for setting in AdvancedSetting.settings where setting.target == nil || setting.target == job.options.platform {
            if let value = job.options.advanced?[setting.id], setting.permits(value) {
                overrides.append("\(setting.id)=\(value)")
            }
        }
        if let scale = job.options.renderScale {
            guard (0.5...1.0).contains(scale) else { throw FlexError("Invalid render scale.") }
            let value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), scale)
            overrides.append("DM_RENDER_SCALE=\(value)")
        }
        if !overrides.isEmpty {
            let settings = root.appendingPathComponent("game.env")
            try (overrides.joined(separator: "\n") + "\n").write(to: settings, atomically: true, encoding: .utf8)
            args += ["--env-file", settings.path]
        }
        if let gpu = job.options.gpu, !gpu.isEmpty {
            guard gpu.range(of: #"^(none|(applegpu_)?g[0-9a-z]+(,(applegpu_)?g[0-9a-z]+)*)$"#,
                            options: .regularExpression) != nil else { throw FlexError("Invalid GPU target.") }
            args += ["--gpu", gpu]
        }
        if job.options.platform == .mac {
            if let prebake = job.options.prebake { args.append(prebake ? "--prebake" : "--no-prebake") }
            if let seen = job.options.seenShaders { args.append(seen ? "--seen-shaders" : "--no-seen-shaders") }
        }
        if job.options.platform == .mac {
            args += ["--platform", "mac-app", "--out", stagedProduct.path]
        } else {
            args += ["--platform", "ios", "--prepare-xcode", "--team-id", job.options.team,
                     "--xcode-workspace", root.appendingPathComponent("NxNative.xcworkspace").path]
        }
        status("Building game")
        try await runEngine(python: python, arguments: args, root: root, staging: staging,
                            keyID: keyID, session: session, line: line)

        var signedApp: URL?
        var proof: ArtifactProof?
        if job.options.platform == .mobile {
            status("Signing in Xcode")
            signedApp = try await sign(work, root: root, options: job.options, device: device,
                                       session: session, line: line)
            if let signedApp {
                status("Packing and checking IPA")
                let payload = root.appendingPathComponent("Payload", isDirectory: true)
                try fm.createDirectory(at: payload, withIntermediateDirectories: true)
                try fm.moveItem(at: signedApp, to: payload.appendingPathComponent(signedApp.lastPathComponent))
                _ = try await session.run("/usr/bin/zip", ["-q", "-0", "-r", "-y", stagedProduct.path, "Payload"],
                                          directory: root, line: line)
                _ = try await session.run(python.path,
                    ["-c", MobileExport.inspectArchive, "verify", stagedProduct.path, root.path], line: line)
                let app = payload.appendingPathComponent(signedApp.lastPathComponent)
                let plist = try MobileExport.plist(app.appendingPathComponent("Info.plist"))
                guard let identifier = plist["CFBundleIdentifier"] as? String else {
                    throw FlexError("The app has no bundle identifier.")
                }
                proof = ArtifactProof(identifier: identifier, sha256: try MobileExport.digest(stagedProduct, using: session))
            }
        } else {
            status("Checking Mac application")
            _ = try await session.run("/usr/bin/codesign", ["--verify", "--strict", stagedProduct.path], line: line)
        }

        if session.cancelled { throw CancellationError() }
        let artifact = try journal.publish(stagedProduct, for: job, proof: proof)
        try await didPublish(artifact, proof)
        journal.acknowledge(job)
        guard let device, let signedApp else {
            return BuildResult(artifact: artifact, installed: nil, installationError: nil)
        }
        status("Installing on device")
        let app = root.appendingPathComponent("Payload").appendingPathComponent(signedApp.lastPathComponent)
        do {
            _ = try await session.run("/usr/bin/xcrun",
                                      ["devicectl", "device", "install", "app", "--device", device.id,
                                       "--timeout", "900", app.path],
                                      line: line)
            return BuildResult(artifact: artifact, installed: true, installationError: nil)
        } catch {
            return BuildResult(artifact: artifact, installed: false, installationError: Self.installationFailure(error))
        }
    }

    func runEngine(
        python: URL, arguments: [String], root: URL, staging: URL, keyID: UUID?,
        session: CommandSession, line: @escaping (String) -> Void
    ) async throws {
        let check = {
            try Self.checkRemainingSpace(at: root)
            try Self.checkRemainingSpace(at: staging)
        }
        let environment = ["DM_COPY_ROMFS": "YES"]
        guard let keyID else {
            _ = try await session.run(python.path, arguments, directory: root,
                                      environment: environment, check: check, line: line)
            return
        }
        let vault = self.vault
        let data = try await Task.detached { try vault.read(keyID) }.value
        guard let data else { throw FlexError("The selected key is missing from Keychain.") }
        if session.cancelled { throw CancellationError() }
        let lease = KeyUse(cache: paths.cache)
        let use = try lease.begin()
        let command = ["-c", KeyUse.supervisor, use.path, String(ProcessInfo.processInfo.processIdentifier),
                       String(data.count), python.path] + arguments
        var failure: Error?
        do {
            _ = try await session.run("/usr/bin/python3", command, directory: root,
                                      environment: environment, captureOutput: false, input: data, check: check) { raw in
                guard raw.first == "{",
                      let event = try? JSONDecoder().decode(BuildProgress.self, from: Data(raw.utf8)),
                      ["stage", "step", "progress", "stage_end"].contains(event.ev),
                      let sanitized = try? JSONEncoder().encode(BuildProgress(
                        ev: event.ev, name: nil, k: event.k, n: event.n, step: nil,
                        frac: event.frac, eta: event.eta
                      )) else { return }
                line(String(decoding: sanitized, as: UTF8.self))
            }
        } catch {
            failure = session.cancelled ? CancellationError() :
                FlexError("NxNative could not build with the selected key version and game files.")
        }
        do { try lease.finish(use) }
        catch { throw failure ?? error }
        if let failure { throw failure }
    }

    static func sourceURLs(_ inputs: [String]) throws -> [URL] {
        let fm = FileManager.default
        guard let first = inputs.first else { throw FlexError("Choose game files or a game folder.") }
        var isDirectory: ObjCBool = false
        if inputs.count == 1, fm.fileExists(atPath: first, isDirectory: &isDirectory), isDirectory.boolValue {
            let contents = try fm.contentsOfDirectory(at: URL(fileURLWithPath: first), includingPropertiesForKeys: nil,
                                                      options: .skipsHiddenFiles)
            let encrypted = try contents.filter { url in
                let ext = url.pathExtension.lowercased()
                guard ext != "nup", packages.contains(ext) else { return false }
                let target = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                if target.isSymbolicLink == true {
                    throw FlexError("Invalid game file: \(url.lastPathComponent)")
                }
                guard target.isRegularFile == true else { return false }
                guard fm.isReadableFile(atPath: url.path) else { throw FlexError("Invalid game file: \(url.lastPathComponent)") }
                return true
            }
            if !encrypted.isEmpty { return encrypted }
            let packageFiles = contents.filter {
                $0.pathExtension.lowercased() == "nup" && fm.isReadableFile(atPath: $0.path)
                    && (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
            if packageFiles.count == 1 { return packageFiles }
            if packageFiles.count > 1 { throw FlexError("Choose one NUP at a time.") }
            let dumpNames: Set<String> = ["base", "updates", "dlc", "exefs", "romfs",
                                          "control", "control.nacp", "icon.jpg"]
            guard contents.contains(where: { ["base", "exefs", "updates"].contains($0.lastPathComponent) }) else {
                throw FlexError("No supported game files found in this folder.")
            }
            let dump = contents.filter { dumpNames.contains($0.lastPathComponent) }
            try dump.forEach(validateDumpPath)
            return dump
        }
        let sources = inputs.map { URL(fileURLWithPath: $0) }
        if sources.count > 1, sources.contains(where: { $0.pathExtension.lowercased() == "nup" }) {
            throw FlexError("Choose one NUP at a time.")
        }
        try sources.forEach { url in
            guard packages.contains(url.pathExtension.lowercased()), fm.isReadableFile(atPath: url.path),
                  try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { throw FlexError("Invalid game file: \(url.lastPathComponent)") }
        }
        return sources
    }

    private static func validateDumpPath(_ path: URL) throws {
        let values = try path.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
        guard values.isSymbolicLink != true, values.isDirectory == true || values.isRegularFile == true else {
            throw FlexError("The extracted game contains a link or unsupported entry: \(path.lastPathComponent)")
        }
        if values.isDirectory == true {
            let children = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil)
            try children.forEach(validateDumpPath)
        }
    }

    private func stageInputs(_ sources: [URL], root: URL, using session: CommandSession) async throws -> URL {
        let directory = root.appendingPathComponent("Inputs")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for original in sources {
            let staged = directory.appendingPathComponent(original.lastPathComponent)
            if fm.fileExists(atPath: staged.path) { throw FlexError("Two files have the same name: \(staged.lastPathComponent)") }
            if Self.packages.contains(original.pathExtension.lowercased()) {
                try fm.createSymbolicLink(at: staged, withDestinationURL: original)
            } else {
                // Clone when the volume permits it. Never follow links while copying an extracted tree.
                _ = try await session.run("/bin/cp", ["-cRP", original.path, staged.path])
                try Self.validateDumpPath(staged)
            }
        }
        return directory
    }

    static func checkRemainingSpace(at path: URL) throws {
        let attrs = try FileManager.default.attributesOfFileSystem(forPath: path.path)
        guard ((attrs[.systemFreeSize] as? NSNumber)?.int64Value ?? 0) >= 4 * 1_073_741_824 else {
            throw FlexError("The build stopped because disk space is low.")
        }
    }

    func apfsContainer(_ url: URL, using session: CommandSession) async -> String? {
        guard let volume = try? url.resourceValues(forKeys: [.volumeURLKey]).volume,
              let xml = try? await session.run("/usr/sbin/diskutil", ["info", "-plist", volume.path]),
              let plist = try? PropertyListSerialization.propertyList(from: Data(xml.utf8), format: nil) as? [String: Any]
        else { return nil }
        return plist["APFSContainerReference"] as? String
    }

    private func checkSpace(_ inputs: [URL], work: URL, export: URL, using session: CommandSession) async throws {
        let attributes: (URL) throws -> [FileAttributeKey: Any] = {
            try fm.attributesOfFileSystem(forPath: $0.path)
        }
        let gib: Int64 = 1_073_741_824
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        let (bytes, snapshotBytes) = try sourceSizes(inputs, keys: keys)
        let local = try attributes(work)
        let external = try attributes(export)
        let leftContainer = await apfsContainer(work, using: session)
        let rightContainer = await apfsContainer(export, using: session)
        let sharedSpace = local[.systemNumber] as? NSNumber == external[.systemNumber] as? NSNumber
            || (leftContainer != nil && leftContainer == rightContainer)
        let workEstimate = bytes * 3 + snapshotBytes + 8 * gib
        let exportEstimate = bytes * 2 + 2 * gib
        let workFree = (local[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        let exportFree = (external[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        guard workFree >= workEstimate + (sharedSpace ? exportEstimate : 0),
              exportFree >= exportEstimate else {
            throw FlexError("Estimated space: \(workEstimate / gib) GiB for the build, \(exportEstimate / gib) GiB for the export.")
        }
    }

    private func sourceSizes(_ inputs: [URL], keys: Set<URLResourceKey>) throws -> (Int64, Int64) {
        var bytes: Int64 = 0
        var snapshotBytes: Int64 = 0
        for source in inputs {
            let url = source.resolvingSymlinksInPath()
            let values = try url.resourceValues(forKeys: keys)
            if values.isDirectory == true {
                guard let entries = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys),
                                                  options: []) else {
                    throw FlexError("Could not read the game folder.")
                }
                for case let entry as URL in entries {
                    let info = try entry.resourceValues(forKeys: keys)
                    if info.isRegularFile == true {
                        let size = Int64(info.fileSize ?? 0)
                        bytes += size
                        snapshotBytes += size
                    }
                }
            } else {
                bytes += Int64(values.fileSize ?? 0)
            }
        }
        return (bytes, snapshotBytes)
    }

    func resolveDevice(_ selected: Device?, using session: CommandSession) async throws -> Device? {
        guard let selected else { return nil }
        guard let device = try await devices(session).first(where: { $0.id == selected.id }),
              let udid = device.udid, !udid.isEmpty else { throw FlexError("The selected device is unavailable.") }
        _ = try await session.run("/usr/bin/xcrun", ["devicectl", "device", "info", "details",
                                  "--device", device.id, "--timeout", "12"])
        return device
    }

    static func installationFailure(_ error: Error) -> String {
        let detail = error.localizedDescription
        if detail.hasPrefix("xcrun (") {
            return "Installation could not be completed. Open the job log for details."
        }
        return detail
    }

    func reinstall(_ job: Job, artifact: URL, device: Device, using session: CommandSession,
                   line: @escaping (String) -> Void) async throws {
        let connected = try await resolveDevice(device, using: session)
        let python = try await Engine(paths: paths).systemPython(session)
        guard let proof = job.artifactProof else {
            throw FlexError("Import this older IPA from Prepare to verify its identity.")
        }
        let root = try ExportJournal(paths: paths).beginReinstall()
        defer { try? fm.removeItem(at: root) }
        let privateCopy = try await copyIPA(artifact, to: root, using: session)
        guard try MobileExport.digest(privateCopy, using: session) == proof.sha256 else {
            throw FlexError("The IPA differs from the export saved in this job.")
        }
        let metadata = try await readIPA(privateCopy, root: root, mode: "import", python: python, using: session, line: line)
        guard metadata.identifier == proof.identifier else {
            throw FlexError("The IPA differs from the export saved in this job.")
        }
        let app = root.appendingPathComponent("Payload").appendingPathComponent(metadata.bundle)
        try await MobileExport.verifyApp(app, root: root, team: job.options.team,
                                        udid: connected?.udid, expectedIdentifier: proof.identifier,
                                        using: session, line: line)
        _ = try await session.run("/usr/bin/xcrun", ["devicectl", "device", "install", "app",
                                  "--device", device.id, "--timeout", "900", app.path], line: line)
    }

    private func sign(
        _ work: URL, root: URL, options: BuildOptions, device: Device?,
        session: CommandSession, line: @escaping (String) -> Void
    ) async throws -> URL {
        let prepared = work.appendingPathComponent("xcode")
        let project = prepared.appendingPathComponent("DmIOS.xcodeproj")
        let info = try MobileExport.plist(prepared.appendingPathComponent("Gen/Info.plist"))
        let identifier = try MobileExport.bundleIdentifier(options.bundleIdentifier,
                                 team: options.team, title: info["DMTitleID"] as? String ?? "")
        let schemes = project.appendingPathComponent("xcshareddata/xcschemes")
        let available = try fm.contentsOfDirectory(at: schemes, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "xcscheme" }
        guard available.count == 1, let scheme = available.first else {
            throw FlexError("Could not identify the NxNative Xcode scheme.")
        }
        let derived = root.appendingPathComponent("DerivedData")
        let products = root.appendingPathComponent("SignedProducts")
        let destination = device?.udid.map { "platform=iOS,id=\($0)" } ?? "generic/platform=iOS"
        var arguments = ["-project", project.path, "-scheme", scheme.deletingPathExtension().lastPathComponent,
                         "-configuration", "Release", "-destination", destination,
                         "-derivedDataPath", derived.path, "-allowProvisioningUpdates"]
        if device != nil { arguments.append("-allowProvisioningDeviceRegistration") }
        arguments += ["DEVELOPMENT_TEAM=\(options.team)", "CODE_SIGN_STYLE=Automatic",
                      "PRODUCT_BUNDLE_IDENTIFIER=\(identifier)", "DM_COPY_ROMFS=YES",
                      "CONFIGURATION_BUILD_DIR=\(products.path)", "build"]
        _ = try await session.run("/usr/bin/xcodebuild", arguments, line: line)
        let app = products.appendingPathComponent("DmIOS.app")
        try await MobileExport.verifyApp(app, root: root, team: options.team, udid: device?.udid,
                                        expectedIdentifier: identifier, using: session, line: line)
        return app
    }
}
