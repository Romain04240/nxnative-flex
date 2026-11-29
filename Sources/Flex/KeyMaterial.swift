import Foundation
import Darwin

enum KeyMaterial {
    static func readFile(_ url: URL) throws -> Data {
        let fd = open(url.resolvingSymlinksInPath().path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw FlexError("Choose a readable prod.keys file.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw FlexError("Choose a readable prod.keys file.")
        }
        let limit = KeychainKeys.maximumFileSize
        guard info.st_size > 0, info.st_size <= limit else { throw KeychainKeyError.invalidSize }
        var data = Data()
        do {
            while data.count <= limit,
                  let chunk = try handle.read(upToCount: limit + 1 - data.count), !chunk.isEmpty {
                data.append(chunk)
            }
        } catch {
            throw FlexError("Choose a readable prod.keys file.")
        }
        guard !data.isEmpty, data.count <= limit else { throw KeychainKeyError.invalidSize }
        return data
    }

}
