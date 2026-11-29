import Foundation

struct Revision: Codable, Identifiable, Hashable {
    let sha: String
    let date: String
    let subject: String
    var id: String { sha }
    var short: String { String(sha.prefix(12)) }

    static let recommended = Revision(
        sha: "e03edbd7706afeb1bf060ee30628478a0851fc4f",
        date: "2026-11-28", subject: "NxNative"
    )

    static func valid(_ sha: String) -> Bool {
        sha.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil
    }
}

struct EngineSelection: Codable {
    var active: Revision?
    var previous: Revision?
}

struct FlexPaths {
    let support: URL
    let cache: URL

    init(support: URL? = nil, cache: URL? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let development = KeychainKeys.hasOfficialIdentity ? "" : " Development"
        self.support = support ?? home.appendingPathComponent("Library/Application Support/NXNative Flex" + development)
        self.cache = cache ?? home.appendingPathComponent("Library/Caches/net.romain04240.nxnativeflex" + development)
    }

    var config: URL { support.appendingPathComponent("configuration.json") }
    var registry: URL { support.appendingPathComponent("engine.json") }
    var engine: URL { support.appendingPathComponent("Engine") }
    var mirror: URL { engine.appendingPathComponent("repository.git") }
    var logs: URL { support.appendingPathComponent("Logs") }
    func checkout(_ sha: String) -> URL { engine.appendingPathComponent("Revisions/\(sha)") }
    func python(_ sha: String) -> URL { checkout(sha).appendingPathComponent(".flex-python/bin/python3") }
}

struct Engine {
    let paths: FlexPaths
    private let git = "/usr/bin/git"
    static let remote = "https://github.com/seedds/nxnative.git"
    private let fm = FileManager.default

    func selection() throws -> EngineSelection {
        guard fm.fileExists(atPath: paths.registry.path) else { return EngineSelection() }
        return try JSONDecoder().decode(EngineSelection.self, from: Data(contentsOf: paths.registry))
    }

    private func save(_ selection: EngineSelection) throws {
        try fm.createDirectory(at: paths.support, withIntermediateDirectories: true)
        try JSONEncoder().encode(selection).write(to: paths.registry, options: .atomic)
    }

    func recent(_ session: CommandSession, limit: Int = 15) async throws -> [Revision] {
        struct Commit: Decodable {
            struct Body: Decodable {
                struct Author: Decodable { let date: String }
                let author: Author
                let message: String
            }
            let sha: String
            let commit: Body
        }
        let url = URL(string: "https://api.github.com/repos/seedds/nxnative/commits?sha=main&per_page=\(limit)")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if session.cancelled { throw CancellationError() }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw FlexError("GitHub HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        return try JSONDecoder().decode([Commit].self, from: data)
            .filter { Revision.valid($0.sha) }
            .map {
                Revision(sha: $0.sha, date: String($0.commit.author.date.prefix(10)),
                         subject: $0.commit.message.components(separatedBy: .newlines).first ?? "")
            }
    }

    func install(
        _ revision: Revision, using session: CommandSession,
        status: @escaping (String) -> Void, log: @escaping (String) -> Void
    ) async throws -> EngineSelection {
        guard Revision.valid(revision.sha) else { throw FlexError("Invalid Git revision") }
        let previous = try selection()
        let checkout = paths.checkout(revision.sha)
        let python = paths.python(revision.sha)
        let builder = checkout.appendingPathComponent("scripts/build_ipa_from_nsp.py")

        try fm.createDirectory(at: checkout.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: paths.mirror.appendingPathComponent("HEAD").path) {
            _ = try await session.run(git, ["init", "--bare", paths.mirror.path], line: log)
        }
        if !fm.fileExists(atPath: checkout.appendingPathComponent(".git").path) {
            if revision.sha != Revision.recommended.sha {
                let official = try await recent(session, limit: 100)
                guard official.contains(where: { $0.sha == revision.sha }) else {
                    throw FlexError("Choose a commit from the recent NxNative main history.")
                }
            }
            status("Downloading NxNative")
            _ = try await session.run(git, ["fetch", "--depth=1", "--no-tags", Self.remote, revision.sha],
                                      directory: paths.mirror, line: log)
            _ = try await session.run(git, ["worktree", "add", "--detach", checkout.path, revision.sha],
                                      directory: paths.mirror, line: log)
        }

        status("Checking revision")
        try await verifyCheckout(revision, using: session)

        status("Preparing Python")
        if !fm.isExecutableFile(atPath: python.path) {
            let interpreter = try await systemPython(session)
            _ = try await session.run(interpreter, ["-m", "venv", python.deletingLastPathComponent()
                .deletingLastPathComponent().path], line: log)
        }
        let probe = "import capstone, fontTools, lz4, nsz, zbic"
        do {
            _ = try await session.run(python.path, ["-c", probe])
        } catch {
            if session.cancelled { throw CancellationError() }
            _ = try await session.run(
                python.path, ["-m", "pip", "install", "--disable-pip-version-check", "--no-cache-dir",
                              "lz4", "capstone>=5,<6", "fonttools", "nsz", "zbic",
                              "backports.zstd; python_version < '3.14'"], line: log
            )
            _ = try await session.run(python.path, ["-c", probe])
        }

        status("Validating NxNative")
        let help = try await session.run(python.path, [builder.path, "--help"], directory: checkout)
        let required = ["--platform", "--prepare-xcode", "--romfs", "--progress", "--work-dir", "--language", "--keys"]
        guard required.allSatisfy(help.contains) else {
            throw FlexError("Unsupported NxNative command interface (\(revision.short))")
        }
        if session.cancelled { throw CancellationError() }
        if previous.active?.sha == revision.sha { return previous }
        let selected = EngineSelection(active: revision, previous: previous.active)
        try save(selected)
        return selected
    }

    func verifyCheckout(_ revision: Revision, using session: CommandSession) async throws {
        let sha = try await session.run(git, ["rev-parse", "HEAD"], directory: paths.checkout(revision.sha))
        guard sha.trimmingCharacters(in: .whitespacesAndNewlines) == revision.sha else {
            throw FlexError("The installed NxNative checkout does not match the selected revision.")
        }
    }

    func systemPython(_ session: CommandSession) async throws -> String {
        let probe = "import platform, sys; assert platform.machine() == 'arm64' and sys.version_info >= (3, 12)"
        let candidates = ["/opt/homebrew/bin/python3.14", "/usr/local/bin/python3.14",
                          "/opt/homebrew/bin/python3.13", "/opt/homebrew/bin/python3.12",
                          "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
        for candidate in candidates where fm.isExecutableFile(atPath: candidate) {
            if session.cancelled { throw CancellationError() }
            if (try? await session.run(candidate, ["-c", probe])) != nil { return candidate }
        }
        throw FlexError("Install an ARM64 Python 3.12+ from python.org or Homebrew.")
    }
}
