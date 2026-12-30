import Foundation

/// Version 1 stored a single blocked headset UID. Version 2 blocked every
/// Bluetooth input by default. Version 3 added fallbacks, an allow list,
/// Continuity blocking, and the input-volume lock. Version 4 stores the
/// blocked microphones as a list.
public struct Configuration: Codable, Equatable {
    public static let currentVersion = 4

    public var version: Int
    public var preferredInputUID: String
    public var fallbackInputUIDs: [String]
    public var allowedInputUIDs: [String]
    public var blockedInputUIDs: [String]
    public var blockBluetoothInputs: Bool
    public var blockContinuityInputs: Bool
    public var lockInputVolume: Bool
    public var lockedInputVolume: Float?
    public var notificationsEnabled: Bool

    public init(preferredInputUID: String, blockedInputUIDs: [String] = [],
                blockBluetoothInputs: Bool = true, fallbackInputUIDs: [String] = [],
                allowedInputUIDs: [String] = [], blockContinuityInputs: Bool = false,
                lockInputVolume: Bool = false, lockedInputVolume: Float? = nil,
                notificationsEnabled: Bool = true) throws {
        version = Self.currentVersion
        self.preferredInputUID = preferredInputUID
        self.fallbackInputUIDs = fallbackInputUIDs
        self.allowedInputUIDs = allowedInputUIDs
        self.blockedInputUIDs = blockedInputUIDs
        self.blockBluetoothInputs = blockBluetoothInputs
        self.blockContinuityInputs = blockContinuityInputs
        self.lockInputVolume = lockInputVolume
        self.lockedInputVolume = lockedInputVolume
        self.notificationsEnabled = notificationsEnabled
        try validate()
    }

    private enum LegacyKeys: String, CodingKey { case blockedInputUID }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard stored <= Self.currentVersion else {
            throw GuardError("These settings were saved by a newer Stereo Guard. Update Stereo Guard to use them.")
        }
        guard stored >= 1 else { throw GuardError("Invalid configuration: unknown settings version \(stored).") }
        version = Self.currentVersion
        preferredInputUID = try container.decode(String.self, forKey: .preferredInputUID)
        fallbackInputUIDs = try container.decodeIfPresent([String].self, forKey: .fallbackInputUIDs) ?? []
        allowedInputUIDs = try container.decodeIfPresent([String].self, forKey: .allowedInputUIDs) ?? []
        if let list = try container.decodeIfPresent([String].self, forKey: .blockedInputUIDs) {
            blockedInputUIDs = list
        } else {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
                .decodeIfPresent(String.self, forKey: .blockedInputUID) ?? ""
            blockedInputUIDs = legacy.isEmpty ? [] : [legacy]
        }
        // Older Zone Vibe configs omit this flag. Treat them as Bluetooth-wide
        // so an upgrade does not keep protecting only one headset.
        blockBluetoothInputs = try container.decodeIfPresent(Bool.self, forKey: .blockBluetoothInputs) ?? true
        blockContinuityInputs = try container.decodeIfPresent(Bool.self, forKey: .blockContinuityInputs) ?? false
        lockInputVolume = try container.decodeIfPresent(Bool.self, forKey: .lockInputVolume) ?? false
        lockedInputVolume = try container.decodeIfPresent(Float.self, forKey: .lockedInputVolume)
        notificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
    }

    public func validate() throws {
        guard !preferredInputUID.isEmpty else {
            throw GuardError("Invalid configuration: preferred microphone UID is required.")
        }
        if blockedInputUIDs.contains(preferredInputUID) {
            throw GuardError("Invalid configuration: preferred and blocked microphones must be different.")
        }
        if fallbackInputUIDs.contains(preferredInputUID) {
            throw GuardError("Invalid configuration: a fallback microphone cannot also be the preferred microphone.")
        }
        if allowedInputUIDs.contains(preferredInputUID) {
            throw GuardError("Invalid configuration: the preferred microphone does not also need an allow-list entry.")
        }
        if Set(fallbackInputUIDs).count != fallbackInputUIDs.count {
            throw GuardError("Invalid configuration: fallback microphones must be unique.")
        }
        if lockInputVolume {
            guard let lockedInputVolume, lockedInputVolume >= 0, lockedInputVolume <= 1 else {
                throw GuardError("Invalid configuration: locked input volume must be between 0 and 1.")
            }
        }
    }

    /// Choosing a new preferred microphone removes it from every other list.
    public mutating func choosePreferred(_ uid: String) {
        preferredInputUID = uid
        fallbackInputUIDs.removeAll { $0 == uid }
        allowedInputUIDs.removeAll { $0 == uid }
        blockedInputUIDs.removeAll { $0 == uid }
    }

    /// Preferred, fallback, and explicitly allowed microphones are never restored away.
    public func isChosen(_ uid: String) -> Bool {
        uid == preferredInputUID || fallbackInputUIDs.contains(uid) || allowedInputUIDs.contains(uid)
    }

    public func blocks(_ device: AudioDevice) -> Bool {
        if isChosen(device.uid) { return false }
        if blockedInputUIDs.contains(device.uid) { return true }
        if blockBluetoothInputs && device.hasInput && device.isBluetooth { return true }
        return blockContinuityInputs && device.hasInput && device.isContinuity
    }

    /// First-run choice: the built-in microphone, else the microphone already
    /// in use, else the only other one. Bluetooth and iPhone inputs never qualify.
    public static func discover(in audio: AudioSnapshot) throws -> Configuration {
        let usable = audio.devices.filter { $0.hasInput && $0.isAlive && !$0.isBluetooth && !$0.isContinuity }
        let builtIn = usable.filter { $0.uid == "BuiltInMicrophoneDevice" }
        let builtInTransport = usable.filter { $0.transport == Transport.builtIn }
        let current = usable.filter { $0.id == audio.inputID }
        for group in [builtIn, builtInTransport, current, usable] where group.count == 1 {
            return try Configuration(preferredInputUID: group[0].uid)
        }
        throw GuardError(usable.isEmpty
            ? "No microphone other than a Bluetooth or iPhone microphone is connected. Connect one, then try again."
            : "Stereo Guard could not tell which microphone to prefer. Select one in Sound settings, then try again.")
    }
}

public enum VolumeLock: Equatable, Sendable {
    case current
    case level(Float)
    case off
}

/// A set of requested changes. Every field is absolute, so applying the same
/// change twice gives the same result, and two quick changes cannot undo each other.
public struct ConfigurationChange: Equatable, Sendable {
    public var preferred: String?
    public var fallbacks: [String]?
    public var allowed: [String]?
    public var blocked: [String]?
    public var addFallbacks: [String] = []
    public var removeFallbacks: [String] = []
    public var addAllowed: [String] = []
    public var removeAllowed: [String] = []
    public var addBlocked: [String] = []
    public var removeBlocked: [String] = []
    public var blockBluetooth: Bool?
    public var blockContinuity: Bool?
    public var volumeLock: VolumeLock?
    public var notifications: Bool?

    public init() {}
    public init(_ build: (inout ConfigurationChange) -> Void) { build(&self) }
    public var isEmpty: Bool { self == ConfigurationChange() }

    public func apply(to configuration: inout Configuration, devices: [AudioDevice]) throws {
        if let preferred { configuration.choosePreferred(preferred) }
        let chosen = configuration.preferredInputUID
        func clean(_ list: [String]) -> [String] {
            var seen: Set<String> = [chosen, ""]
            return list.filter { seen.insert($0).inserted }
        }
        if let fallbacks { configuration.fallbackInputUIDs = clean(fallbacks) }
        if let allowed { configuration.allowedInputUIDs = clean(allowed) }
        if let blocked { configuration.blockedInputUIDs = clean(blocked) }

        configuration.fallbackInputUIDs = clean(configuration.fallbackInputUIDs + addFallbacks)
            .filter { !removeFallbacks.contains($0) && !addBlocked.contains($0) }
        configuration.allowedInputUIDs = clean(configuration.allowedInputUIDs + addAllowed)
            .filter { !removeAllowed.contains($0) && !addBlocked.contains($0) }
        configuration.blockedInputUIDs = clean(configuration.blockedInputUIDs + addBlocked)
            .filter { !removeBlocked.contains($0) && !addFallbacks.contains($0) && !addAllowed.contains($0) }

        if let blockBluetooth { configuration.blockBluetoothInputs = blockBluetooth }
        if let blockContinuity { configuration.blockContinuityInputs = blockContinuity }
        if let notifications { configuration.notificationsEnabled = notifications }
        switch volumeLock {
        case nil: break
        case .off:
            configuration.lockInputVolume = false
            configuration.lockedInputVolume = nil
        case .level(let level):
            configuration.lockInputVolume = true
            configuration.lockedInputVolume = level
        case .current:
            guard let level = devices.first(where: { $0.uid == configuration.preferredInputUID })?.inputVolume else {
                throw GuardError("The preferred microphone does not expose a volume control.")
            }
            configuration.lockInputVolume = true
            configuration.lockedInputVolume = level
        }
        try configuration.validate()
    }
}
