import Foundation

/// Stereo Guard files live in the current user's home folder. The older
/// Zone Vibe Mic Guard paths are kept only so an upgrade can migrate them.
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
    public var configuration: URL { directory.appendingPathComponent("configuration.json") }
    public var pause: URL { directory.appendingPathComponent("pause.json") }
    public var health: URL { directory.appendingPathComponent("health.json") }
    public var knownDevices: URL { directory.appendingPathComponent("known-devices.json") }
    public var lastAudioDevice: URL { directory.appendingPathComponent("last-audio-device.json") }
    public var menuSettings: URL { directory.appendingPathComponent("menu-settings.json") }
    public var menuApp: URL { home.appendingPathComponent("Applications/Stereo Guard.app") }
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
        let config = try read(Configuration.self, from: paths.configuration)
        try config.validate()
        return config
    }
    public static func pause(at paths: InstallationPaths) throws -> PauseState {
        guard FileManager.default.fileExists(atPath: paths.pause.path) else { return PauseState() }
        return try read(PauseState.self, from: paths.pause)
    }
}

public struct Health: Codable {
    public let checkedAt: Date
    public let state: String
    public let message: String
    public let processID: Int32
    public init(state: String, message: String) {
        checkedAt = Date(); self.state = state; self.message = message
        processID = ProcessInfo.processInfo.processIdentifier
    }
}

public struct StatusInput: Codable, Equatable {
    public var name: String
    public var uid: String
    public var bluetooth: Bool
    public var continuity: Bool
    public var current: Bool
    public var allowed: Bool
    public var available: Bool

    public init(name: String, uid: String, bluetooth: Bool, continuity: Bool, current: Bool, allowed: Bool,
                available: Bool = true) {
        self.name = name; self.uid = uid; self.bluetooth = bluetooth
        self.continuity = continuity; self.current = current; self.allowed = allowed
        self.available = available
    }
}

public struct StatusReport: Codable, Equatable {
    public var product: String
    public var policy: String
    public var input: String
    public var output: String
    public var quality: String
    public var qualityDetail: String
    public var clients: [String]
    public var health: String
    public var helper: String
    public var preferredUID: String
    public var fallbackUIDs: [String]
    public var allowedUIDs: [String]
    public var blockBluetooth: Bool
    public var blockContinuity: Bool
    public var lockInputVolume: Bool
    public var battery: String
    public var notifications: Bool
    public var inputs: [StatusInput]
    public var bluetoothDevices: [StatusBluetooth]
    public var outputFormat: String
    public var callCause: String
    public var callAdvice: String
    public var lingeringCall: Bool
    public var pauseUntilApp: String
    public var lastAudioDevice: String
    public var batteryPercent: Int

    public init(product: String = "Stereo Guard", policy: String, input: String, output: String,
                quality: String, qualityDetail: String, clients: [String], health: String, helper: String,
                preferredUID: String = "", fallbackUIDs: [String] = [], allowedUIDs: [String] = [],
                blockBluetooth: Bool = true, blockContinuity: Bool = false, lockInputVolume: Bool = false,
                battery: String = "", notifications: Bool = true, inputs: [StatusInput] = [],
                bluetoothDevices: [StatusBluetooth] = [], outputFormat: String = "",
                callCause: String = "", callAdvice: String = "", lingeringCall: Bool = false,
                pauseUntilApp: String = "", lastAudioDevice: String = "", batteryPercent: Int = -1) {
        self.product = product; self.policy = policy; self.input = input; self.output = output
        self.quality = quality; self.qualityDetail = qualityDetail; self.clients = clients
        self.health = health; self.helper = helper
        self.preferredUID = preferredUID; self.fallbackUIDs = fallbackUIDs; self.allowedUIDs = allowedUIDs
        self.blockBluetooth = blockBluetooth; self.blockContinuity = blockContinuity
        self.lockInputVolume = lockInputVolume; self.battery = battery; self.notifications = notifications
        self.inputs = inputs; self.bluetoothDevices = bluetoothDevices
        self.outputFormat = outputFormat; self.callCause = callCause; self.callAdvice = callAdvice
        self.lingeringCall = lingeringCall; self.pauseUntilApp = pauseUntilApp
        self.lastAudioDevice = lastAudioDevice; self.batteryPercent = batteryPercent
    }
}
