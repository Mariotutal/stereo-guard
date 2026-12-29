import Foundation
import Darwin
import MicGuardCore

struct ProcessResult { let status: Int32; let output: String }
@discardableResult
func execute(_ program: String, _ arguments: [String], timeout: TimeInterval = 8) throws -> ProcessResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: program)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe; process.standardError = pipe
    try process.run()
    let handle = pipe.fileHandleForReading
    let box = ProcessOutputBox()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .utility).async {
        box.data = handle.readDataToEndOfFile()
        group.leave()
    }
    let deadline = Date().addingTimeInterval(timeout)
    while process.isRunning && Date() < deadline {
        Thread.sleep(forTimeInterval: 0.05)
    }
    if process.isRunning {
        process.terminate()
        process.waitUntilExit()
        group.wait()
        throw GuardError("\(program) did not finish in time.")
    }
    group.wait()
    return ProcessResult(status: process.terminationStatus, output: String(decoding: box.data, as: UTF8.self))
}

private final class ProcessOutputBox {
    var data = Data()
}

func launchctlLoaded(_ label: String) -> Bool {
    (try? execute("/bin/launchctl", ["print", "gui/\(getuid())/\(label)"]).status) == 0
}

func launchctlBootout(_ label: String) throws {
    guard launchctlLoaded(label) else { return }
    let result = try execute("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
    guard result.status == 0 else { throw GuardError("Could not stop login service: \(result.output)") }
}

func launchctlBootstrap(_ agent: URL) throws {
    let result = try execute("/bin/launchctl", ["bootstrap", "gui/\(getuid())", agent.path])
    guard result.status == 0 else { throw GuardError("Could not activate login service: \(result.output)") }
}

struct LaunchService: LoginService {
    let paths: InstallationPaths
    var target: String { "gui/\(getuid())/\(InstallationPaths.label)" }
    func isLoaded() -> Bool { launchctlLoaded(InstallationPaths.label) }
    func stop() throws { try launchctlBootout(InstallationPaths.label) }
    func start(agent: URL) throws {
        let start = Date()
        try launchctlBootstrap(agent)
        // The original helper has no health file. It can still be restarted on rollback.
        if let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: agent), format: nil) as? [String: Any],
           let arguments = plist["ProgramArguments"] as? [String], !arguments.contains("run") {
            guard isLoaded() else { throw GuardError("Previous login service could not be restored.") }
            return
        }
        // bootstrap success alone does not prove that the child started correctly.
        for _ in 0..<40 {
            if let health = try? Storage.read(Health.self, from: paths.health),
               health.checkedAt >= start, kill(health.processID, 0) == 0 {
                return
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw GuardError("Login service did not report readiness. Check Background Items permissions and 'log show --last 5m --predicate 'subsystem == \"\(InstallationPaths.label)\"''.")
    }
}
