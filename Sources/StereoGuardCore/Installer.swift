import Darwin
import Foundation

public protocol LoginService {
    func isLoaded() -> Bool
    func stop() throws
    func start(agent: URL) throws
}

/// Installs in place. Only the executable, its LaunchAgent, and (when it really
/// changes) configuration.json are touched. Every other file stays where it is,
/// so a new kind of saved state cannot be lost by an upgrade.
public struct Installer {
    public let paths: InstallationPaths
    public init(paths: InstallationPaths) { self.paths = paths }

    public func agentData() throws -> Data {
        let properties: [String: Any] = [
            "Label": InstallationPaths.label,
            "ProgramArguments": [paths.executable.path, "run"],
            "RunAtLoad": true, "KeepAlive": true, "ThrottleInterval": 10,
            "ProcessType": "Background",
            // Runtime diagnostics use macOS unified logging, not unbounded files.
        ]
        return try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
    }

    /// `configuration` is nil when the existing settings should stay as they are.
    public func install(binary: URL, configuration: Configuration?,
                        service: LoginService?, stageOnly: Bool = false) throws {
        try configuration?.validate()
        // Check everything that can be checked before stopping a working helper.
        if configuration == nil { _ = try Storage.configuration(at: paths) }
        let fm = FileManager.default
        let hadDirectory = fm.fileExists(atPath: paths.directory.path)
        let hadExecutable = fm.fileExists(atPath: paths.executable.path)
        let oldAgent = try? Data(contentsOf: paths.agent)
        let oldConfiguration = try? Data(contentsOf: paths.configuration)
        let newAgent = try agentData()

        try fm.createDirectory(at: paths.directory, withIntermediateDirectories: true)
        try fm.createDirectory(at: paths.agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        let wasLoaded = !stageOnly && (service?.isLoaded() ?? false)
        // Copies first. A failure here leaves the working helper running untouched.
        do {
            try remove(paths.stagedExecutable)
            try fm.copyItem(at: binary, to: paths.stagedExecutable)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.stagedExecutable.path)
            try remove(paths.previousExecutable)
            if hadExecutable { try fm.copyItem(at: paths.executable, to: paths.previousExecutable) }
        } catch {
            try? remove(paths.stagedExecutable)
            if !hadDirectory { try? remove(paths.directory) }
            throw GuardError("Install could not prepare the new helper: \(error)")
        }
        do {
            if wasLoaded { try service?.stop() }
            // rename(2) replaces the executable in one step, so the path the
            // LaunchAgent points at always holds a complete helper.
            try rename(paths.stagedExecutable, over: paths.executable)
            if let configuration {
                try Storage.withSettingsLock(paths) { try Storage.write(configuration, to: paths.configuration) }
            }
            try newAgent.write(to: paths.agent, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.agent.path)
            if !stageOnly { try service?.start(agent: paths.agent) }
        } catch {
            let failure = error
            do {
                if !stageOnly, service?.isLoaded() == true { try service?.stop() }
                try remove(paths.stagedExecutable)
                if hadExecutable { try rename(paths.previousExecutable, over: paths.executable) }
                else { try remove(paths.executable) }
                try put(oldConfiguration, at: paths.configuration, permissions: 0o600)
                try put(oldAgent, at: paths.agent, permissions: 0o644)
                if !hadDirectory { try remove(paths.directory) }
                if wasLoaded { try service?.start(agent: paths.agent) }
            } catch {
                throw GuardError("Install failed: \(failure). Restoring the previous helper also failed: \(error). Your settings are still in \(paths.directory.path).")
            }
            throw GuardError(hadExecutable ? "Install failed; the previous helper was restored: \(failure)" : "Install failed: \(failure)")
        }
        try? remove(paths.previousExecutable)
    }

    public func uninstall(service: LoginService) throws {
        if service.isLoaded() { try service.stop() }
        for url in [paths.agent, paths.menuAgent, paths.directory, paths.legacyAgent] { try remove(url) }
    }

    private func remove(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    private func rename(_ source: URL, over destination: URL) throws {
        guard Darwin.rename(source.path, destination.path) == 0 else {
            throw GuardError("Could not replace the helper: \(String(cString: strerror(errno))).")
        }
    }

    private func put(_ data: Data?, at url: URL, permissions: Int) throws {
        guard let data else { try remove(url); return }
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }
}
