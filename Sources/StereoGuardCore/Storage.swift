import Foundation
import Darwin

/// Stereo Guard files live in the current user's home folder. Each file has one
/// kind of writer: commands write settings (under a lock the helper shares), the
/// running helper writes what it observes, and the menu app writes its own
/// settings. `status` writes nothing.
public struct InstallationPaths {
    public static let label = "local.stereoguard"
    public static let menuLabel = "local.stereoguard.menu"
    public static let legacyLabel = "local.zonevibe.micguard"
    public let home: URL
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }
    public var directory: URL { home.appendingPathComponent("Library/Application Support/StereoGuard") }
    public var legacyDirectory: URL { home.appendingPathComponent("Library/Application Support/ZoneVibeMicGuard") }
    public var agent: URL { home.appendingPathComponent("Library/LaunchAgents/\(Self.label).plist") }
    public var menuAgent: URL { home.appendingPathComponent("Library/LaunchAgents/\(Self.menuLabel).plist") }
    public var legacyAgent: URL { home.appendingPathComponent("Library/LaunchAgents/\(Self.legacyLabel).plist") }
    public var executable: URL { directory.appendingPathComponent("micguard") }
    public var previousExecutable: URL { directory.appendingPathComponent("micguard.previous") }
    public var stagedExecutable: URL { directory.appendingPathComponent("micguard.new") }
    // Written by commands.
    public var configuration: URL { directory.appendingPathComponent("configuration.json") }
    public var pause: URL { directory.appendingPathComponent("pause.json") }
    public var settingsLock: URL { directory.appendingPathComponent("settings.lock") }
    // Written by the running helper.
    public var health: URL { directory.appendingPathComponent("health.json") }
    public var knownDevices: URL { directory.appendingPathComponent("known-devices.json") }
    public var lastAudioDevice: URL { directory.appendingPathComponent("last-audio-device.json") }
    public var runLock: URL { directory.appendingPathComponent("micguard.lock") }
    // Written by the menu app.
    public var menuSettings: URL { directory.appendingPathComponent("menu-settings.json") }
    public var menuApp: URL { home.appendingPathComponent("Applications/Stereo Guard.app") }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: executable.path) }
}

public enum Storage {
    public static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func configuration(at paths: InstallationPaths) throws -> Configuration {
        guard FileManager.default.fileExists(atPath: paths.configuration.path) else {
            throw GuardError("Stereo Guard is not set up yet. Choose Enable in the menu, or run 'micguard install'.")
        }
        let config = try read(Configuration.self, from: paths.configuration)
        try config.validate()
        return config
    }

    /// An unreadable pause file counts as "not paused". A damaged file must not
    /// be able to switch protection off.
    public static func pause(at paths: InstallationPaths) -> PauseState {
        (try? read(PauseState.self, from: paths.pause)) ?? PauseState()
    }

    /// Serializes read-modify-write of settings across the menu, Terminal, and the helper.
    public static func withSettingsLock<T>(_ paths: InstallationPaths, _ body: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: paths.directory, withIntermediateDirectories: true)
        let descriptor = open(paths.settingsLock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw GuardError("Could not open the settings lock.") }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw GuardError("Could not lock the settings.") }
        return try body()
    }

    public static func updateConfiguration(at paths: InstallationPaths,
                                           _ change: (inout Configuration) throws -> Void) throws {
        try withSettingsLock(paths) {
            var current = try configuration(at: paths)
            try change(&current)
            try current.validate()
            try write(current, to: paths.configuration)
        }
    }

    /// Computes the next pause from the current one, and returns the previous one.
    @discardableResult
    public static func updatePause(at paths: InstallationPaths,
                                   _ change: (PauseState) throws -> PauseState) throws -> PauseState {
        try withSettingsLock(paths) {
            let previous = pause(at: paths)
            let next = try change(previous)
            if next != previous || !FileManager.default.fileExists(atPath: paths.pause.path) {
                try write(next, to: paths.pause)
            }
            return previous
        }
    }
}

/// What the running helper last did. The menu app reads events from here
/// instead of guessing them from human-readable messages.
public struct Health: Codable, Equatable {
    public static let staleAfter: TimeInterval = 45
    public var checkedAt: Date
    public var state: String
    public var message: String
    public var processID: Int32
    /// Absent in 0.7.0 and earlier.
    public var helperVersion: String?
    public var restoreCount: Int?
    public var lastRestore: RestoreRecord?

    public init(state: String, message: String, restoreCount: Int? = nil, lastRestore: RestoreRecord? = nil,
                checkedAt: Date = Date(), helperVersion: String? = ProductVersion.current,
                processID: Int32 = ProcessInfo.processInfo.processIdentifier) {
        self.checkedAt = checkedAt; self.state = state; self.message = message
        self.processID = processID; self.helperVersion = helperVersion
        self.restoreCount = restoreCount; self.lastRestore = lastRestore
    }

    public var isProcessAlive: Bool { processID > 0 && kill(processID, 0) == 0 }
}
