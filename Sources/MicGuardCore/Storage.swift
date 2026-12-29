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

    public init(product: String = "Stereo Guard", policy: String, input: String, output: String,
                quality: String, qualityDetail: String, clients: [String], health: String, helper: String) {
        self.product = product; self.policy = policy; self.input = input; self.output = output
        self.quality = quality; self.qualityDetail = qualityDetail; self.clients = clients
        self.health = health; self.helper = helper
    }
}
