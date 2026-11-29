import Foundation
import CryptoKit
import Security

struct AppleIdentity: Identifiable, Hashable {
    let id: String
    let team: String
    let certificate: Data

    static func available(using session: CommandSession) async throws -> [AppleIdentity] {
        let output = try await session.run("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"])
        let fingerprints = Set(output.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            guard line.contains("\"Apple Development:") else { return nil }
            return line.split(whereSeparator: \.isWhitespace).dropFirst().first.map(String.init)
        })
        guard !fingerprints.isEmpty else { return [] }
        var result: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassCertificate, kSecReturnRef: true, kSecMatchLimit: kSecMatchLimitAll
        ] as CFDictionary, &result)
        guard status == errSecSuccess, let certificates = result as? [SecCertificate] else { return [] }
        var found: [String: AppleIdentity] = [:]
        for certificate in certificates {
            let data = SecCertificateCopyData(certificate) as Data
            let hash = Insecure.SHA1.hash(data: data).map { String(format: "%02X", $0) }.joined()
            guard fingerprints.contains(hash),
                  let values = SecCertificateCopyValues(certificate, [kSecOIDX509V1SubjectName] as CFArray, nil)
                    as? [String: [String: Any]],
                  let fields = values[kSecOIDX509V1SubjectName as String]?[kSecPropertyKeyValue as String]
                    as? [[String: Any]],
                  let team = fields.first(where: {
                      $0[kSecPropertyKeyLabel as String] as? String == kSecOIDOrganizationalUnitName as String
                  })?[kSecPropertyKeyValue as String] as? String,
                  team.range(of: #"^[A-Z0-9]{10}$"#, options: .regularExpression) != nil else { continue }
            found[hash] = AppleIdentity(id: hash, team: team, certificate: data)
        }
        return found.values.sorted { ($0.team, $0.id) < ($1.team, $1.id) }
    }
}

extension MobileExport {
    static func signedEntitlements(_ app: URL, using session: CommandSession) async throws -> [String: Any] {
        let text = try await session.run("/usr/bin/codesign", ["-d", "--entitlements", ":-", "--xml", app.path])
        guard let start = text.range(of: "<?xml") ?? text.range(of: "<plist"),
              let end = text.range(of: "</plist>"), start.lowerBound < end.upperBound else { return [:] }
        let data = Data(text[start.lowerBound..<end.upperBound].utf8)
        return try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] ?? [:]
    }

    static func profileData(_ profile: URL) throws -> Data {
        try profileData(Data(contentsOf: profile))
    }

    private static func profileData(_ message: Data) throws -> Data {
        // A trusted CMS signature alone is insufficient. Require Apple's iPhone provisioning chain.
        let appleRootCA = "b0b1730ecbc7ff4505142c49f1295e6eda6bcaed7e2c68c5be91b5a11001f024"
        let iphoneCertificationAuthority = "c6a6f35c3bee9a9413a063919f61b8400f50f708ac867f462c2d029ba9505ed2"
        var decoderReference: CMSDecoder?
        guard CMSDecoderCreate(&decoderReference) == errSecSuccess, let decoder = decoderReference,
              message.withUnsafeBytes({ buffer in
                  guard let bytes = buffer.baseAddress else { return errSecParam }
                  return CMSDecoderUpdateMessage(decoder, bytes, buffer.count)
              }) == errSecSuccess,
              CMSDecoderFinalizeMessage(decoder) == errSecSuccess else {
            throw FlexError("The provisioning profile is not authentic.")
        }
        var count = 0
        var status: CMSSignerStatus = .unsigned
        var trust: SecTrust?
        var content: CFData?
        guard CMSDecoderGetNumSigners(decoder, &count) == errSecSuccess, count == 1,
              CMSDecoderCopySignerStatus(decoder, 0, SecPolicyCreateBasicX509(), false, &status, &trust, nil) == errSecSuccess,
              status == .valid, let trust,
              CMSDecoderCopyContent(decoder, &content) == errSecSuccess, let content else {
            throw FlexError("The provisioning profile is not authentic.")
        }
        guard SecTrustEvaluateWithError(trust, nil),
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], chain.count == 3,
              let root = chain.last, fingerprint(root) == appleRootCA,
              fingerprint(chain[1]) == iphoneCertificationAuthority,
              let signer = chain.first,
              SecCertificateCopySubjectSummary(signer) as String? == "Apple iPhone OS Provisioning Profile Signing" else {
            throw FlexError("The provisioning profile signing certificates could not be verified.")
        }
        return content as Data
    }

    private static func fingerprint(_ certificate: SecCertificate) -> String {
        SHA256.hash(data: SecCertificateCopyData(certificate) as Data).map { String(format: "%02x", $0) }.joined()
    }

    static func validateEntitlements(_ signed: [String: Any], profile: [String: Any], identifier: String) throws {
        guard let allowed = profile["Entitlements"] as? [String: Any],
              let allowedID = allowed["application-identifier"] as? String,
              let prefix = allowedID.split(separator: ".").first,
              signed["application-identifier"] as? String == "\(prefix).\(identifier)" else {
            throw FlexError("The signed app identifier does not match its profile.")
        }
        for (key, value) in signed {
            guard let matched = allowed[key], allows(value, with: matched) else {
                throw FlexError("The profile does not authorize all app capabilities.")
            }
        }
    }

    private static func allows(_ wanted: Any, with allowed: Any) -> Bool {
        switch (wanted, allowed) {
        case let (text as String, pattern as String):
            return pattern.hasSuffix("*") ? text.hasPrefix(pattern.dropLast()) : text == pattern
        case let (items as [Any], patterns as [Any]):
            return items.allSatisfy { item in patterns.contains { allows(item, with: $0) } }
        case let (items as [String: Any], patterns as [String: Any]):
            return items.allSatisfy { key, item in patterns[key].map { allows(item, with: $0) } == true }
        case let (a as NSObject, b as NSObject):
            return a.isEqual(b)
        default:
            return false
        }
    }

    static func requireDeviceBinary(_ app: URL, using session: CommandSession) async throws {
        let info = try plist(app.appendingPathComponent("Info.plist"))
        guard let executable = info["CFBundleExecutable"] as? String,
              !executable.isEmpty, executable != ".", executable != "..", !executable.contains("/") else {
            throw FlexError("The app executable is unavailable.")
        }
        let binary = app.appendingPathComponent(executable)
        let architectures = try await session.run("/usr/bin/xcrun", ["lipo", "-archs", binary.path])
            .split(whereSeparator: \.isWhitespace).map(String.init)
        let physical = Set(["arm64", "arm64e", "armv7", "armv7s"])
        guard architectures.contains(where: { $0 == "arm64" || $0 == "arm64e" }),
              architectures.allSatisfy(physical.contains) else {
            throw FlexError("Choose an app built for a physical iPhone or iPad.")
        }
        for architecture in architectures {
            let build = try await session.run("/usr/bin/xcrun", ["vtool", "-arch", architecture, "-show-build", binary.path])
            guard isIOSDeviceBuild(build) else {
                throw FlexError("Choose an app built for a physical iPhone or iPad.")
            }
        }
        let loads = try await session.run("/usr/bin/xcrun", ["otool", "-l", binary.path])
        let encrypted = loads.split(whereSeparator: \.isNewline).contains { line in
            let parts = line.split(whereSeparator: \.isWhitespace)
            return parts.first == "cryptid" && parts.last != "0"
        }
        guard !encrypted else { throw FlexError("This IPA contains an encrypted executable.") }
    }

    static func isIOSDeviceBuild(_ build: String) -> Bool {
        let lines = build.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace) }
        let platforms = lines.filter { $0.first == "platform" }.compactMap { $0.last?.uppercased() }
        if !platforms.isEmpty { return platforms.allSatisfy { $0 == "IOS" || $0 == "2" } }
        return lines.contains { $0.first == "cmd" && $0.last == "LC_VERSION_MIN_IPHONEOS" }
    }

    static func resign(_ app: URL, identifier: String, profile: URL, root: URL,
                       team: String, udid: String?, using session: CommandSession,
                       line: @escaping (String) -> Void) async throws {
        let fm = FileManager.default
        try requireStandaloneApp(app)
        let message = try Data(contentsOf: profile)
        let data = try profileData(message)
        try verifyProfile(data, team: team, identifier: identifier, udid: udid)
        guard let properties = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let allowed = properties["Entitlements"] as? [String: Any],
              let appID = allowed["application-identifier"] as? String,
              let prefix = appID.split(separator: ".").first,
              let certificates = properties["DeveloperCertificates"] as? [Data] else {
            throw FlexError("The provisioning profile cannot be used.")
        }
        let candidates = try await AppleIdentity.available(using: session)
        guard let identity = candidates.first(where: { $0.team == team && certificates.contains($0.certificate) }) else {
            throw FlexError("No local Apple Development identity matches this profile.")
        }
        let existingSignature = try? await session.run("/usr/bin/codesign", ["-d", app.path])
        var entitlements: [String: Any] = [:]
        if existingSignature != nil {
            entitlements = try await signedEntitlements(app, using: session)
        }
        let expectedID = "\(prefix).\(identifier)"
        if let current = entitlements["application-identifier"] as? String, current != expectedID {
            throw FlexError("The profile would change this app's identity.")
        }
        entitlements["application-identifier"] = expectedID
        entitlements["com.apple.developer.team-identifier"] = team
        try validateEntitlements(entitlements, profile: properties, identifier: identifier)
        let file = root.appendingPathComponent("sign-entitlements.plist")
        try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0).write(to: file)
        let embedded = app.appendingPathComponent("embedded.mobileprovision")
        if fm.fileExists(atPath: embedded.path) { try fm.removeItem(at: embedded) }
        try message.write(to: embedded, options: .atomic)
        _ = try await session.run("/usr/bin/codesign", ["--force", "--sign", identity.id,
            "--entitlements", file.path, "--generate-entitlement-der", app.path], line: line)
    }

    private static func requireStandaloneApp(_ app: URL) throws {
        let fm = FileManager.default
        guard let entries = fm.enumerator(at: app, includingPropertiesForKeys: nil) else {
            throw FlexError("The app bundle could not be read.")
        }
        for case let url as URL in entries {
            if ["appex", "app", "framework", "dylib", "xpc"].contains(url.pathExtension.lowercased()) {
                throw FlexError("Use an Xcode archive to sign an app with nested code.")
            }
        }
    }

    static func digest(_ url: URL, using session: CommandSession) throws -> String {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var digest = SHA256()
        while let data = try input.read(upToCount: 4 * 1024 * 1024), !data.isEmpty {
            if session.cancelled { throw CancellationError() }
            digest.update(data: data)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
