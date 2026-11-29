import Foundation

enum MobileExport {
    static func bundleIdentifier(_ explicit: String?, team: String, title: String) throws -> String {
        if let explicit, !explicit.isEmpty {
            guard explicit.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil,
                  explicit.utf8.count <= 155 else { throw FlexError("Enter a valid bundle identifier.") }
            return explicit
        }
        guard title.range(of: #"^[a-fA-F0-9]{16}$"#, options: .regularExpression) != nil else {
            throw FlexError("NxNative did not provide the game title ID.")
        }
        return "net.nxnativeflex.\(team.lowercased()).game.\(title.lowercased())"
    }

    static func verifyProfile(_ data: Data, team: String, identifier: String, udid: String?,
                              now: Date = Date()) throws {
        guard let p = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let teams = p["TeamIdentifier"] as? [String], teams.contains(team),
              let expiry = p["ExpirationDate"] as? Date, expiry > now,
              let entitlements = p["Entitlements"] as? [String: Any],
              let appID = entitlements["application-identifier"] as? String,
              let separator = appID.firstIndex(of: ".") else {
            throw FlexError("The provisioning profile does not match the team or has expired.")
        }
        let allowedID = String(appID[appID.index(after: separator)...])
        let matches = allowedID == identifier
            || (allowedID.hasSuffix("*") && identifier.hasPrefix(allowedID.dropLast()))
        guard matches else { throw FlexError("The profile does not authorize this bundle identifier.") }
        if let udid, (p["ProvisionsAllDevices"] as? Bool) != true {
            let devices = p["ProvisionedDevices"] as? [String] ?? []
            guard devices.contains(where: { $0.caseInsensitiveCompare(udid) == .orderedSame }) else {
                throw FlexError("The provisioning profile does not authorize the selected device.")
            }
        }
    }

    static func verifyApp(_ app: URL, root: URL, team: String, udid: String?,
                          expectedIdentifier: String? = nil, using session: CommandSession, line: @escaping (String) -> Void) async throws {
        _ = try await session.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path], line: line)
        let actualTeam = try await verifyBundleProfile(app, root: root, team: team, udid: udid,
                                      expectedIdentifier: expectedIdentifier, using: session)
        let fm = FileManager.default
        if fm.fileExists(atPath: app.appendingPathComponent("Watch").path) {
            throw FlexError("This IPA contains a Watch app. Install it with Xcode.")
        }
        var pending = [app]
        while let parent = pending.popLast() {
            for (directory, suffix) in [("PlugIns", "appex"), ("AppClips", "app")] {
                let folder = parent.appendingPathComponent(directory)
                guard fm.fileExists(atPath: folder.path) else { continue }
                let bundles = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                for bundle in bundles where bundle.pathExtension.lowercased() == suffix {
                    _ = try await verifyBundleProfile(bundle, root: root, team: actualTeam, udid: udid,
                                                  expectedIdentifier: nil, using: session)
                    pending.append(bundle)
                }
            }
        }
    }

    private static func verifyBundleProfile(_ app: URL, root: URL, team: String, udid: String?,
                                            expectedIdentifier: String?, using session: CommandSession) async throws -> String {
        let info = try plist(app.appendingPathComponent("Info.plist"))
        guard let identifier = info["CFBundleIdentifier"] as? String else {
            throw FlexError("The signed app does not have a bundle identifier.")
        }
        if let expectedIdentifier, identifier != expectedIdentifier {
            throw FlexError("The signed app does not use the requested bundle identifier.")
        }
        let signing = try await session.run("/usr/bin/codesign", ["-dvv", app.path])
        let actual = signing.split(whereSeparator: \.isNewline)
            .first(where: { $0.hasPrefix("TeamIdentifier=") })
            .map { String($0.dropFirst("TeamIdentifier=".count)) }
        guard let actual, actual.range(of: #"^[A-Z0-9]{10}$"#, options: .regularExpression) != nil,
              team.isEmpty || actual == team else {
            throw FlexError("The app signature does not match the selected team.")
        }
        let profile = app.appendingPathComponent("embedded.mobileprovision")
        let data = try profileData(profile)
        try verifyProfile(data, team: actual, identifier: identifier, udid: udid)
        guard let decoded = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let authorized = decoded["DeveloperCertificates"] as? [Data] else {
            throw FlexError("The provisioning profile cannot be used.")
        }
        let certDir = root.appendingPathComponent("Certificates-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: certDir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: certDir) }
        let prefix = certDir.appendingPathComponent("cert").path
        _ = try await session.run("/usr/bin/codesign", ["-d", "--extract-certificates=\(prefix)", app.path])
        let leaf = try Data(contentsOf: URL(fileURLWithPath: prefix + "0"))
        guard authorized.contains(leaf) else {
            throw FlexError("The profile does not authorize the app signing certificate.")
        }
        let entitlements = try await signedEntitlements(app, using: session)
        try validateEntitlements(entitlements, profile: decoded, identifier: identifier)
        return actual
    }

    static func plist(_ url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw FlexError("Invalid property list: \(url.lastPathComponent)")
        }
        return plist
    }

    static let inspectArchive = #"""
import hashlib
import io
import os
import plistlib
import shutil
import stat
import struct
import sys
import unicodedata
import zipfile
from pathlib import Path, PurePosixPath

max_entries = 250000
max_catalog = 64 * 1024**2
max_path_bytes = 1024
max_path_depth = 32
central_header = struct.Struct(zipfile.structCentralDir)

def check_catalog(data, declared):
    offset = count = 0
    while offset < len(data):
        count += 1
        if count > max_entries:
            raise SystemExit("The IPA catalog is too large")
        if offset + central_header.size > len(data):
            raise zipfile.BadZipFile("Truncated IPA catalog")
        fields = central_header.unpack_from(data, offset)
        if fields[zipfile._CD_SIGNATURE] != zipfile.stringCentralDir:
            raise zipfile.BadZipFile("Invalid IPA catalog")
        start = offset + central_header.size
        name_end = start + fields[zipfile._CD_FILENAME_LENGTH]
        offset = name_end + fields[zipfile._CD_EXTRA_FIELD_LENGTH] + fields[zipfile._CD_COMMENT_LENGTH]
        if offset > len(data):
            raise zipfile.BadZipFile("Truncated IPA catalog")
        if name_end - start > max_path_bytes or data.count(b"/", start, name_end) > max_path_depth:
            raise SystemExit("The IPA contains an unexpected path")
        if fields[zipfile._CD_COMPRESS_TYPE] not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
            raise SystemExit("The IPA uses an unsupported compression method")
    if count != declared:
        raise SystemExit("The IPA catalog has an invalid entry count")

class ArchiveStream(io.BufferedReader):
    catalog = None
    catalog_checked = False

    def read(self, size=-1):
        if size > max_catalog:
            raise SystemExit("The IPA catalog is too large")
        start = self.tell()
        data = super().read(max_catalog + 1 if size < 0 else size)
        if self.catalog is not None:
            offset, length, entries = self.catalog
            # The end-record scan can start with a central entry when there is a long comment.
            if (start, size) == (offset, length):
                if len(data) != length:
                    raise zipfile.BadZipFile("Truncated IPA catalog")
                check_catalog(data, entries)
                self.catalog_checked = True
        return data

def open_catalog(stream):
    end = zipfile._EndRecData(stream)
    if end is None:
        raise zipfile.BadZipFile("Missing IPA catalog")
    size = end[zipfile._ECD_SIZE]
    entries = end[zipfile._ECD_ENTRIES_TOTAL]
    if size > max_catalog or entries > max_entries:
        raise SystemExit("The IPA catalog is too large")
    end_offset = end[zipfile._ECD_LOCATION]
    if end[zipfile._ECD_SIGNATURE] == zipfile.stringEndArchive64:
        stream.seek(end_offset)
        signature = stream.read(4)
        # Older Python releases report the classic footer instead of the start of the ZIP64 footer.
        if signature == zipfile.stringEndArchive:
            end_offset -= zipfile.sizeEndCentDir64 + zipfile.sizeEndCentDir64Locator
        elif signature != zipfile.stringEndArchive64:
            raise zipfile.BadZipFile("Invalid ZIP64 catalog location")
    if end_offset < size:
        raise zipfile.BadZipFile("Invalid IPA catalog location")
    stream.catalog = (end_offset - size, size, entries)
    try:
        archive = zipfile.ZipFile(stream)
        if not stream.catalog_checked:
            archive.close()
            raise zipfile.BadZipFile("The IPA catalog could not be checked")
        return archive
    finally:
        stream.catalog = None

def stream_entry(archive, item, target=None):
    size = 0
    with archive.open(item) as source:
        while block := source.read(1024**2):
            size += len(block)
            if target is not None:
                target.write(block)
    if size != item.file_size:
        raise zipfile.BadZipFile("The IPA has an invalid file size")

mode, ipa, root = sys.argv[1:]
root = Path(root)
with ArchiveStream(open(ipa, "rb", buffering=0)) as stream, open_catalog(stream) as archive:
    def source_state():
        record = os.fstat(stream.fileno())
        return (record.st_size, record.st_mtime_ns, record.st_ctime_ns)
    initial_state = source_state()
    entries = archive.infolist()
    if len(entries) > max_entries:
        raise SystemExit("The IPA catalog is too large")
    apps = {item.filename.split("/")[1] for item in entries
            if item.filename.startswith("Payload/") and item.filename.split("/")[1].endswith(".app")}
    if len(apps) != 1:
        raise SystemExit("The IPA must contain one main app")
    bundle = apps.pop()
    prefix = "Payload/" + bundle + "/"
    files = {}
    ancillary = []
    folded = {}
    directory_keys = set()
    path_index_bytes = 0
    for item in entries:
        name = item.filename
        path = PurePosixPath(name)
        if (len(name.encode("utf-8")) > max_path_bytes or len(path.parts) > max_path_depth
                or path.is_absolute() or ".." in path.parts or "\\" in name
                or str(path) != name.rstrip("/") or stat.S_ISLNK(item.external_attr >> 16)):
            raise SystemExit("The IPA contains an unexpected path")
        if not (name.startswith(prefix) or name == "Payload/"):
            if mode in ("inspect", "inspectDigest", "import") and path.parts and path.parts[0] != "Payload":
                if mode == "import" and not item.is_dir():
                    ancillary.append(item)
                continue
            raise SystemExit("The IPA contains an unexpected path")
        for depth in range(1, len(path.parts) + 1):
            segment = "/".join(path.parts[:depth])
            canonical = unicodedata.normalize("NFC", segment).casefold()
            if canonical in folded and folded[canonical] != segment:
                raise SystemExit("The IPA contains conflicting paths")
            if canonical not in folded:
                path_index_bytes += len(canonical.encode("utf-8")) + len(segment.encode("utf-8"))
                if len(folded) >= max_entries or path_index_bytes > max_catalog:
                    raise SystemExit("The IPA catalog is too large")
                folded[canonical] = segment
            if depth < len(path.parts) or item.is_dir():
                directory_keys.add(segment)
        if not item.is_dir():
            if name in files:
                raise SystemExit("The IPA contains a duplicate file")
            files[name] = item
    if directory_keys.intersection(files):
        raise SystemExit("The IPA contains conflicting paths")
    info_name = prefix + "Info.plist"
    if info_name not in files or files[info_name].file_size > 1048576:
        raise SystemExit("The IPA has no valid Info.plist")
    plist = archive.read(files[info_name])
    if len(plist) != files[info_name].file_size:
        raise zipfile.BadZipFile("The IPA has an invalid file size")
    info = plistlib.loads(plist)
    executable = info.get("CFBundleExecutable")
    if not isinstance(executable, str) or not executable or "/" in executable:
        raise SystemExit("The IPA has no valid executable name")
    required = [executable]
    if mode in ("verify", "extract"):
        required += ["embedded.mobileprovision", "_CodeSignature/CodeResources"]
    if any(prefix + name not in files or files[prefix + name].file_size == 0 for name in required):
        raise SystemExit("The IPA is missing required app files")
    if mode in ("inspect", "inspectDigest", "import"):
        import json
        identifier = info.get("CFBundleIdentifier")
        if not isinstance(identifier, str) or not identifier:
            raise SystemExit("The app has no bundle identifier")
        label = info.get("CFBundleDisplayName") or info.get("CFBundleName") or bundle[:-4]
        version = info.get("CFBundleShortVersionString") or info.get("CFBundleVersion") or ""
        metadata = {"bundle": bundle, "identifier": identifier, "name": str(label),
                    "version": str(version), "hasProfile": prefix+"embedded.mobileprovision" in files,
                    "unpackedSize": sum(item.file_size for item in files.values())}
        if mode == "inspectDigest":
            digest = hashlib.sha256()
            stream.seek(0)
            while block := stream.read(4 * 1024**2):
                digest.update(block)
            if source_state() != initial_state:
                raise SystemExit("The selected IPA changed after analysis.")
            metadata["digest"] = digest.hexdigest()
        print(json.dumps(metadata))
        if mode in ("inspect", "inspectDigest"):
            sys.exit(0)
    def contains_romfs(folder):
        return any((name == folder + "romfs.img" or name.startswith(folder + "romfs/"))
                   and item.file_size > 0 for name, item in files.items())

    top_directories = {name[len(prefix):].split("/", 1)[0] for name in files}
    programs = {folder for folder in top_directories if folder.startswith("p") and folder[1:].isdigit()}
    if mode in ("verify", "extract"):
        if bundle != "DmIOS.app":
            raise SystemExit("The IPA is not a NxNative game export")
        if programs:
            if "p0" not in programs or not all(contains_romfs(prefix + program + "/") for program in programs):
                raise SystemExit("The IPA is missing a program's RomFS")
        elif not contains_romfs(prefix):
            raise SystemExit("The IPA does not contain the game's RomFS")
    if mode in ("verify", "checkImport"):
        expected = {}
        for folder, dirs, names in os.walk(root / "Payload" / bundle):
            for name in dirs + names:
                source = Path(folder) / name
                if source.is_symlink():
                    raise SystemExit("An IPA resource unexpectedly uses a symbolic link")
                if source.is_file():
                    expected[source.relative_to(root).as_posix()] = source.stat().st_size
        if expected != {name: item.file_size for name, item in files.items()}:
            raise SystemExit("The IPA does not match the signed app")
        for item in files.values():
            stream_entry(archive, item)
    else:
        unpacked = sum(item.file_size for item in files.values())
        if shutil.disk_usage(root).free < unpacked + 1024**3:
            raise SystemExit("Not enough disk space to install from this IPA")
        for item in ancillary:
            stream_entry(archive, item)
        for name, item in files.items():
            output = root / name
            output.parent.mkdir(parents=True, exist_ok=True)
            with output.open("xb") as target:
                stream_entry(archive, item, target)
            permissions = (item.external_attr >> 16) & 0o777
            if permissions:
                (root / name).chmod(permissions)
"""#
}
