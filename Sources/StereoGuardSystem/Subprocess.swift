import Darwin
import Foundation
import StereoGuardCore

public struct SubprocessResult {
    public let status: Int32
    public let output: Data
    public let errorText: String
    public var outputText: String { String(decoding: output, as: UTF8.self) }
}

public enum Subprocess {
    /// Runs a program and waits. Never call this on the main thread of the app.
    /// A nil timeout waits as long as the program needs.
    public static func run(_ executable: URL, _ arguments: [String], timeout: TimeInterval?) throws -> SubprocessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()

        let outputBox = DataBox(), errorBox = DataBox()
        let readers = DispatchGroup()
        for (pipe, box) in [(output, outputBox), (errors, errorBox)] {
            DispatchQueue.global(qos: .userInitiated).async(group: readers) {
                box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            }
        }
        if let timeout, exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                exited.wait()
            }
            throw GuardError("\(executable.lastPathComponent) did not finish in time.")
        } else if timeout == nil {
            exited.wait()
        }
        readers.wait()
        return SubprocessResult(status: process.terminationStatus, output: outputBox.data,
                                errorText: String(decoding: errorBox.data, as: UTF8.self))
    }

    public static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 8) throws -> SubprocessResult {
        try run(URL(fileURLWithPath: path), arguments, timeout: timeout)
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}
