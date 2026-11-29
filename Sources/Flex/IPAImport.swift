import Foundation
import CryptoKit

struct IPARequest: Codable {
    let identifier: String
    let profile: String?
    let digest: String?
    var unpackedSize: Int64? = nil
}

struct IPAMetadata: Decodable, Equatable {
    let bundle: String
    let identifier: String
    let name: String
    let version: String
    let hasProfile: Bool
    var digest: String?
    var unpackedSize: Int64? = nil
}

extension Builder {
    func readIPA(_ url: URL, root: URL, mode: String, python: String,
                 using session: CommandSession, line: @escaping (String) -> Void = { _ in }) async throws -> IPAMetadata {
        do {
            let result = try await session.run(python, ["-c", MobileExport.inspectArchive, mode, url.path, root.path], line: line)
            return try JSONDecoder().decode(IPAMetadata.self, from: Data(result.utf8))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let last = error.localizedDescription.split(whereSeparator: \.isNewline).last.map(String.init)
            switch last {
            case "The IPA must contain one main app":
                throw FlexError("The archive must contain one main app.")
            case "The IPA contains an unexpected path", "The IPA contains conflicting paths", "The IPA contains a duplicate file":
                throw FlexError("The IPA has conflicting or unsupported paths.")
            case "The IPA catalog is too large":
                throw FlexError("The IPA catalog is too large.")
            case "The IPA catalog has an invalid entry count":
                throw FlexError("The IPA catalog has an invalid entry count.")
            case "The IPA uses an unsupported compression method":
                throw FlexError("The IPA uses an unsupported compression method.")
            case "The selected IPA changed after analysis.":
                throw FlexError("The selected IPA changed after analysis.")
            case "Not enough disk space to install from this IPA":
                throw FlexError("Not enough disk space for the IPA and its export.")
            default:
                throw FlexError("Could not read this IPA.")
            }
        }
    }

    func inspectImport(_ url: URL, using session: CommandSession) async throws -> IPAMetadata {
        if url.pathExtension.lowercased() == "xcarchive" {
            let fingerprint = try archiveFingerprint(url, readMainInfo: true, using: session)
            guard fingerprint.mainInfo.count == 1, let (bundle, plist) = fingerprint.mainInfo.first,
                  let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] else {
                throw FlexError("The archive must contain one main app.")
            }
            guard let identifier = info["CFBundleIdentifier"] as? String else {
                throw FlexError("The app has no bundle identifier.")
            }
            return IPAMetadata(bundle: bundle, identifier: identifier,
                               name: info["CFBundleDisplayName"] as? String ?? String(bundle.dropLast(4)),
                               version: info["CFBundleShortVersionString"] as? String ?? "", hasProfile: false,
                               digest: fingerprint.digest, unpackedSize: fingerprint.size)
        }
        let python = try await Engine(paths: paths).systemPython(session)
        return try await readIPA(url, root: paths.cache, mode: "inspectDigest", python: python, using: session)
    }

    private func archiveFingerprint(_ root: URL, readMainInfo: Bool = false, using session: CommandSession)
        throws -> (digest: String, size: Int64, appSize: Int64, mainInfo: [String: Data]) {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let location = root.standardizedFileURL
        let attrs = try location.resourceValues(forKeys: keys)
        let failure = FlexError("The Xcode archive must contain only files and directories.")
        guard attrs.isDirectory == true, attrs.isSymbolicLink != true else { throw failure }
        var scanError: Error?
        guard let entries = FileManager.default.enumerator(at: location, includingPropertiesForKeys: Array(keys),
                    errorHandler: { _, error in scanError = error; return false }) else { throw failure }
        var inventory: [String] = []
        for case let entry as URL in entries {
            inventory.append(String(entry.standardizedFileURL.path.dropFirst(location.path.count + 1)))
        }
        if let scanError { throw scanError }
        var digest = SHA256()
        var size: Int64 = 0
        var appSize: Int64 = 0
        var mainInfo: [String: Data] = [:]
        for relative in inventory.sorted() {
            if session.cancelled { throw CancellationError() }
            let entry = location.appendingPathComponent(relative)
            let values = try entry.resourceValues(forKeys: keys)
            guard values.isSymbolicLink != true else { throw failure }
            digest.update(data: Data(relative.utf8))
            if values.isDirectory == true {
                digest.update(data: Data([0, 0]))
            } else if values.isRegularFile == true, let count = values.fileSize, count >= 0 {
                digest.update(data: Data([0, 1]))
                let components = relative.split(separator: "/")
                if readMainInfo, count <= 1_048_576, components.count == 4,
                   components[0] == "Products", components[1] == "Applications",
                   components[2].hasSuffix(".app"), components[3] == "Info.plist" {
                    let plist = try Data(contentsOf: entry)
                    mainInfo[String(components[2])] = plist
                    digest.update(data: Data(SHA256.hash(data: plist).map { String(format: "%02x", $0) }.joined().utf8))
                } else {
                    digest.update(data: Data(try MobileExport.digest(entry, using: session).utf8))
                }
                size += Int64(count)
                if relative.hasPrefix("Products/Applications/") { appSize += Int64(count) }
            } else { throw failure }
        }
        return (digest.finalize().map { String(format: "%02x", $0) }.joined(), size, appSize, mainInfo)
    }

    private func checkImportSpace(work: URL, export: URL, localBytes: Int64, exportBytes: Int64,
                                  using session: CommandSession) async throws {
        let fm = FileManager.default
        let local = try fm.attributesOfFileSystem(forPath: work.path)
        let destination = try fm.attributesOfFileSystem(forPath: export.path)
        let localContainer = await apfsContainer(work, using: session)
        let exportContainer = await apfsContainer(export, using: session)
        let shared = local[.systemNumber] as? NSNumber == destination[.systemNumber] as? NSNumber
            || (localContainer != nil && localContainer == exportContainer)
        let reserve: Int64 = 1_073_741_824
        guard (local[.systemFreeSize] as? NSNumber)?.int64Value ?? 0 >= localBytes + (shared ? exportBytes : 0) + reserve,
              (destination[.systemFreeSize] as? NSNumber)?.int64Value ?? 0 >= exportBytes + reserve else {
            throw FlexError("Not enough disk space for the IPA and its export.")
        }
    }

    func copyIPA(_ url: URL, to root: URL, using session: CommandSession) async throws -> URL {
        let resolved = url.resolvingSymlinksInPath()
        let values = try resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize else { throw FlexError("Choose an IPA file.") }
        let attrs = try FileManager.default.attributesOfFileSystem(forPath: root.path)
        guard (attrs[.systemFreeSize] as? NSNumber)?.int64Value ?? 0 > Int64(size) + 1_073_741_824 else {
            throw FlexError("Not enough disk space for a private IPA copy.")
        }
        let copy = root.appendingPathComponent("Input.ipa")
        _ = try await session.run("/bin/cp", ["-cP", resolved.path, copy.path])
        return copy
    }

    func importIPA(_ job: Job, request: IPARequest, session: CommandSession, status: @escaping (String) -> Void,
                   didPublish: @escaping (URL, ArtifactProof?) async throws -> Void,
                   line: @escaping (String) -> Void) async throws -> BuildResult {
        guard let path = job.inputs.first, let device = try await resolveDevice(job.options.device, using: session) else {
            throw FlexError("Choose a physical iPhone or iPad.")
        }
        let source = URL(fileURLWithPath: path)
        let python = try await Engine(paths: paths).systemPython(session)
        let journal = ExportJournal(paths: paths)
        let (root, staging) = try journal.begin(job)
        defer { try? journal.clearAttempt(job) }
        status("Checking IPA")
        let input: URL
        guard let digest = request.digest else { throw FlexError("The selected IPA changed after analysis.") }
        let isArchive = source.pathExtension.lowercased() == "xcarchive"
        let resignsIPA = request.profile != nil && !isArchive
        if isArchive {
            let current = try archiveFingerprint(source, using: session)
            guard current.digest == digest else { throw FlexError("The selected IPA changed after analysis.") }
            try await checkImportSpace(work: root, export: staging, localBytes: current.size + current.appSize * 2,
                                       exportBytes: current.appSize, using: session)
            let snapshot = root.appendingPathComponent("Input.xcarchive")
            _ = try await session.run("/bin/cp", ["-cRP", source.path, snapshot.path])
            guard try archiveFingerprint(snapshot, using: session).digest == digest else {
                throw FlexError("The selected IPA changed after analysis.")
            }
            let options = root.appendingPathComponent("ExportOptions.plist")
            let data = try PropertyListSerialization.data(fromPropertyList: [
                "method": "debugging", "teamID": job.options.team, "signingStyle": "automatic"
            ], format: .xml, options: 0)
            try data.write(to: options)
            let xcodeOutput = root.appendingPathComponent("XcodeExport")
            status("Signing in Xcode")
            _ = try await session.run("/usr/bin/xcodebuild", ["-exportArchive", "-archivePath", snapshot.path,
                "-exportPath", xcodeOutput.path, "-exportOptionsPlist", options.path, "-allowProvisioningUpdates"], line: line)
            let files = try FileManager.default.contentsOfDirectory(at: xcodeOutput, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "ipa" }
            guard files.count == 1, let exported = files.first else { throw FlexError("Xcode did not export one IPA.") }
            input = exported
        } else {
            let bytes = (try source.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
            let sourceBytes = Int64(bytes)
            let unpacked = request.unpackedSize ?? sourceBytes
            guard unpacked >= 0, unpacked <= Int64.max / 4 else {
                throw FlexError("Not enough disk space for the IPA and its export.")
            }
            try await checkImportSpace(work: root, export: staging, localBytes: sourceBytes + unpacked,
                                       exportBytes: resignsIPA ? unpacked : sourceBytes, using: session)
            input = try await copyIPA(source, to: root, using: session)
            guard try MobileExport.digest(input, using: session) == digest else {
                throw FlexError("The selected IPA changed after analysis.")
            }
        }
        let metadata = try await readIPA(input, root: root, mode: "import", python: python, using: session, line: line)
        guard metadata.identifier == request.identifier else { throw FlexError("The selected IPA changed after analysis.") }
        let app = root.appendingPathComponent("Payload").appendingPathComponent(metadata.bundle)
        try await MobileExport.requireDeviceBinary(app, using: session)
        if let profile = request.profile, resignsIPA {
            status("Signing IPA")
            try await MobileExport.resign(app, identifier: metadata.identifier, profile: URL(fileURLWithPath: profile),
                                          root: root, team: job.options.team, udid: device.udid,
                                          using: session, line: line)
        }
        do {
            try await MobileExport.verifyApp(app, root: root, team: job.options.team, udid: device.udid,
                                             expectedIdentifier: metadata.identifier, using: session, line: line)
        } catch let error as FlexError where isArchive &&
                error.localizedDescription == "The provisioning profile does not authorize the selected device." {
            throw FlexError("Register the selected device with this team in Xcode, then try again.")
        }
        status("Packing and checking IPA")
        let artifact = staging.appendingPathComponent(job.name).appendingPathExtension("ipa")
        let exportBytes = resignsIPA ? (metadata.unpackedSize ?? 0) :
            Int64(try input.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        try await checkImportSpace(work: root, export: staging, localBytes: 0,
                                   exportBytes: exportBytes, using: session)
        if resignsIPA {
            _ = try await session.run("/usr/bin/zip", ["-q", "-0", "-r", "-y", artifact.path, "Payload"],
                                      directory: root, line: line)
            _ = try await session.run(python,
                ["-c", MobileExport.inspectArchive, "checkImport", artifact.path, root.path], line: line)
        } else {
            _ = try await session.run("/bin/cp", ["-cP", input.path, artifact.path])
        }
        let proof = ArtifactProof(identifier: metadata.identifier, sha256: try MobileExport.digest(artifact, using: session))
        if session.cancelled { throw CancellationError() }
        let published = try journal.publish(artifact, for: job, proof: proof)
        try await didPublish(published, proof)
        journal.acknowledge(job)
        status("Installing on device")
        do {
            _ = try await session.run("/usr/bin/xcrun", ["devicectl", "device", "install", "app",
                                      "--device", device.id, "--timeout", "900", app.path], line: line)
            return BuildResult(artifact: published, installed: true, installationError: nil)
        } catch {
            return BuildResult(artifact: published, installed: false, installationError: Self.installationFailure(error))
        }
    }
}
