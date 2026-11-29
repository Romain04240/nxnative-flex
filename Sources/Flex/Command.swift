import Foundation
import Darwin

struct FlexError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

final class CommandSession: @unchecked Sendable {
    private let lock = NSLock()
    private var child: Process?
    private var stopped = false

    var cancelled: Bool { lock.withLock { stopped } }

    func cancel() {
        lock.withLock {
            stopped = true
            if child?.isRunning == true { child?.terminate() }
        }
    }

    func run(
        _ executable: String, _ arguments: [String], directory: URL? = nil,
        environment: [String: String] = [:], captureOutput: Bool = true, input: Data? = nil,
        check: (() throws -> Void)? = nil, line: @escaping (String) -> Void = { _ in }
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try self.execute(executable, arguments, directory, environment, captureOutput, input, check, line)
                })
            }
        }
    }

    private func execute(
        _ executable: String, _ arguments: [String], _ directory: URL?,
        _ environment: [String: String], _ captureOutput: Bool, _ input: Data?,
        _ check: (() throws -> Void)?, _ line: (String) -> Void
    ) throws -> String {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        let writePipe = input.map { _ in Pipe() }
        process.standardInput = writePipe.map { $0 as Any } ?? FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        let archiveAndPython = ["ZIP", "ZIPOPT", "UNZIP", "UNZIPOPT", "PYTHONPATH", "PYTHONHOME"]
        var env = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("DM_") && !archiveAndPython.contains($0.key)
        }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["PYTHONUNBUFFERED"] = "1"
        process.environment = env.merging(environment) { _, new in new }
        defer { lock.withLock { child = nil } }
        try lock.withLock {
            if stopped { throw CancellationError() }
            try process.run()
            child = process
        }
        if let input, let writer = writePipe?.fileHandleForWriting {
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? writer.write(contentsOf: input)
            try? writer.close()
        }

        let reader = pipe.fileHandleForReading
        var pending = Data()
        var tail = Data()
        var descriptor = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN | POLLHUP), revents: 0)
        var stoppingSince: TimeInterval?
        var lastCheck: TimeInterval = 0
        var failure: Error?
        var finishedSince: TimeInterval?
        var eof = false
        let runsNxNativeBuild = arguments.first?.hasSuffix("/build_ipa_from_nsp.py") == true
        while true {
            let now = ProcessInfo.processInfo.systemUptime
            if let check, !cancelled, failure == nil, now - lastCheck > 0.5 {
                lastCheck = now
                do { try check() } catch {
                    failure = error
                    if process.isRunning { process.terminate() }
                }
            }
            if cancelled || failure != nil {
                if stoppingSince == nil { stoppingSince = now }
                // NxNative's supervisor waits five seconds before escalation and up to two more for its tools to exit.
                let grace: TimeInterval = input != nil ? 24 : (runsNxNativeBuild ? 9 : 5)
                if now - (stoppingSince ?? now) > grace, process.isRunning {
                    _ = Darwin.kill(process.processIdentifier, SIGKILL)
                }
            }
            if !process.isRunning {
                if finishedSince == nil { finishedSince = now }
                if eof || now - (finishedSince ?? now) > 1 { break }
            }
            if eof {
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            descriptor.revents = 0
            let ready = Darwin.poll(&descriptor, 1, 150)
            if ready < 0 && errno == EINTR { continue }
            if ready < 0 {
                failure = FlexError("The command output could not be read.")
                if process.isRunning { process.terminate() }
                eof = true
                continue
            }
            if ready == 0 { continue }
            let data = reader.availableData
            if data.isEmpty { eof = true; continue }
            if captureOutput {
                tail.append(data)
                if tail.count > 2_000_000 { tail.removeFirst(tail.count - 2_000_000) }
            }
            pending.append(data)
            while let newline = pending.firstIndex(of: 10) {
                line(String(decoding: pending[..<newline], as: UTF8.self))
                pending.removeSubrange(...newline)
            }
            if pending.count > 1_000_000 {
                line(String(decoding: pending, as: UTF8.self))
                pending.removeAll(keepingCapacity: true)
            }
        }
        if !pending.isEmpty { line(String(decoding: pending, as: UTF8.self)) }
        process.waitUntilExit()
        if cancelled { throw CancellationError() }
        if let failure { throw failure }
        let output = String(decoding: tail, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            let hint = output.split(separator: "\n").suffix(8).joined(separator: "\n")
            throw FlexError("\(process.executableURL?.lastPathComponent ?? executable) (\(process.terminationStatus))\n\(hint)")
        }
        return output
    }
}
