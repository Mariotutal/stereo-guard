import Foundation

public protocol LoginService {
    func isLoaded() -> Bool
    func stop() throws
    func start(agent: URL) throws
}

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

    /// Optional login item that reopens the menu bar app. Protection does not
    /// depend on this agent; the helper LaunchAgent is the one with KeepAlive.
    public func menuAgentData() throws -> Data {
        let properties: [String: Any] = [
            "Label": InstallationPaths.menuLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", paths.menuApp.path],
            "RunAtLoad": true, "KeepAlive": false,
        ]
        return try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
    }

    /// Stage on the destination filesystem, then swap. Failed activation restores
    /// the previous files and previous loaded/unloaded service state.
    public func install(binary: URL, configuration: Configuration,
                        service: LoginService?, stageOnly: Bool = false) throws {
        try configuration.validate()
        let fm = FileManager.default
        let parent = paths.directory.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        try fm.createDirectory(at: paths.agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        let staged = parent.appendingPathComponent(".micguard-stage-\(UUID().uuidString)")
        let backup = parent.appendingPathComponent(".micguard-backup-\(UUID().uuidString)")
        try fm.createDirectory(at: staged, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staged) }
        let newBinary = staged.appendingPathComponent("micguard")
        try fm.copyItem(at: binary, to: newBinary)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: newBinary.path)
        try Storage.write(configuration, to: staged.appendingPathComponent("configuration.json"))
        if fm.fileExists(atPath: paths.pause.path) {
            // Validate before stopping the current working service.
            _ = try Storage.pause(at: paths)
            try fm.copyItem(at: paths.pause, to: staged.appendingPathComponent("pause.json"))
        }
        if fm.fileExists(atPath: paths.knownDevices.path) {
            try fm.copyItem(at: paths.knownDevices, to: staged.appendingPathComponent("known-devices.json"))
        }
        if fm.fileExists(atPath: paths.lastAudioDevice.path) {
            try fm.copyItem(at: paths.lastAudioDevice, to: staged.appendingPathComponent("last-audio-device.json"))
        }
        if fm.fileExists(atPath: paths.menuSettings.path) {
            try fm.copyItem(at: paths.menuSettings, to: staged.appendingPathComponent("menu-settings.json"))
        }
        let newAgent = try agentData()
        let oldAgent = fm.fileExists(atPath: paths.agent.path) ? try Data(contentsOf: paths.agent) : nil
        let oldMenuAgent = fm.fileExists(atPath: paths.menuAgent.path) ? try Data(contentsOf: paths.menuAgent) : nil
        let hadDirectory = fm.fileExists(atPath: paths.directory.path)
        let wasLoaded = !stageOnly && (service?.isLoaded() ?? false)
        if wasLoaded { try service?.stop() }
        var backedUp = false
        var installed = false
        do {
            if hadDirectory { try fm.moveItem(at: paths.directory, to: backup); backedUp = true }
            try fm.moveItem(at: staged, to: paths.directory); installed = true
            try newAgent.write(to: paths.agent, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.agent.path)
            if fm.fileExists(atPath: paths.menuApp.path) {
                try menuAgentData().write(to: paths.menuAgent, options: .atomic)
            }
            if !stageOnly { try service?.start(agent: paths.agent) }
        } catch {
            let failure = error
            do {
                if !stageOnly, service?.isLoaded() == true { try service?.stop() }
                if installed { try fm.removeItem(at: paths.directory) }
                if backedUp { try fm.moveItem(at: backup, to: paths.directory) }
                if let oldAgent { try oldAgent.write(to: paths.agent, options: .atomic) }
                else if fm.fileExists(atPath: paths.agent.path) { try fm.removeItem(at: paths.agent) }
                if let oldMenuAgent { try oldMenuAgent.write(to: paths.menuAgent, options: .atomic) }
                else if fm.fileExists(atPath: paths.menuAgent.path) { try fm.removeItem(at: paths.menuAgent) }
                if wasLoaded { try service?.start(agent: paths.agent) }
            } catch {
                throw GuardError("Install failed: \(failure). Rollback also failed: \(error). Backup, if present: \(backup.path)")
            }
            throw GuardError("Install failed; previous installation restored: \(failure)")
        }
        if backedUp { try? fm.removeItem(at: backup) }
    }

    public func uninstall(service: LoginService) throws {
        if service.isLoaded() { try service.stop() }
        let fm = FileManager.default
        if fm.fileExists(atPath: paths.agent.path) { try fm.removeItem(at: paths.agent) }
        if fm.fileExists(atPath: paths.menuAgent.path) { try fm.removeItem(at: paths.menuAgent) }
        if fm.fileExists(atPath: paths.directory.path) { try fm.removeItem(at: paths.directory) }
        if fm.fileExists(atPath: paths.legacyAgent.path) { try fm.removeItem(at: paths.legacyAgent) }
    }
}
