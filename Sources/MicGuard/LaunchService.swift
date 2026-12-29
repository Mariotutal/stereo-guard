import Foundation
import Darwin
import MicGuardCore

struct ProcessResult { let status: Int32; let output: String }
@discardableResult
func execute(_ program: String, _ arguments: [String]) throws -> ProcessResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: program)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe; process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return ProcessResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
}

struct LaunchService: LoginService {
    let paths: InstallationPaths
    var target: String { "gui/\(getuid())/\(InstallationPaths.label)" }
    func isLoaded() -> Bool { (try? execute("/bin/launchctl", ["print", target]).status) == 0 }
    func stop() throws {
        let result = try execute("/bin/launchctl", ["bootout", target])
        guard result.status == 0 else { throw GuardError("Could not stop login service: \(result.output)") }
    }
    func start(agent: URL) throws {
        let start = Date()
        let result = try execute("/bin/launchctl", ["bootstrap", "gui/\(getuid())", agent.path])
        guard result.status == 0 else { throw GuardError("Could not activate login service: \(result.output)") }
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
