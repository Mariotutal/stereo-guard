import Darwin
import Foundation
import StereoGuardCore

public struct LaunchService: LoginService {
    public let paths: InstallationPaths
    public init(paths: InstallationPaths) { self.paths = paths }

    public static func isLoaded(_ label: String) -> Bool {
        (try? Subprocess.run("/bin/launchctl", ["print", "gui/\(getuid())/\(label)"]).status) == 0
    }

    public static func bootout(_ label: String) throws {
        guard isLoaded(label) else { return }
        let result = try Subprocess.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        // The service can still be shutting down when bootout returns.
        for _ in 0..<50 where isLoaded(label) { Thread.sleep(forTimeInterval: 0.1) }
        guard !isLoaded(label) else { throw GuardError("Could not stop the login service: \(result.errorText)") }
    }

    public func isLoaded() -> Bool { Self.isLoaded(InstallationPaths.label) }
    public func stop() throws { try Self.bootout(InstallationPaths.label) }

    public func start(agent: URL) throws {
        let start = Date()
        let result = try Subprocess.run("/bin/launchctl", ["bootstrap", "gui/\(getuid())", agent.path])
        guard result.status == 0 else {
            throw GuardError("Could not start the login service. Allow Stereo Guard in System Settings → General → Login Items. \(result.errorText)")
        }
        // bootstrap success alone does not prove that the child started correctly.
        // The first launch of a new binary can take a few seconds.
        for _ in 0..<100 {
            if let health = try? Storage.read(Health.self, from: paths.health),
               health.checkedAt >= start, health.isProcessAlive { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw GuardError("The login service did not report readiness. Check System Settings → General → Login Items.")
    }
}
