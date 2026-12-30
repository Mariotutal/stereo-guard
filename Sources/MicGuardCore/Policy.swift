import Foundation

/// Core Audio transport type codes. Stereo Guard treats Bluetooth Classic
/// and Bluetooth LE headsets as the same playback-quality problem.
public enum Transport {
    public static let unknown: UInt32 = 0
    public static let builtIn: UInt32 = 0x626c746e // 'bltn'
    public static let bluetooth: UInt32 = 0x626c7565 // 'blue'
    public static let bluetoothLE: UInt32 = 0x626c6561 // 'blea'
    public static let usb: UInt32 = 0x75736220 // 'usb '
    public static let continuityWired: UInt32 = 0x63637764 // 'ccwd'
    public static let continuityWireless: UInt32 = 0x6363776c // 'ccwl'
    public static let continuityLegacy: UInt32 = 0x63636170 // 'ccap'

    public static func isBluetooth(_ transport: UInt32) -> Bool {
        transport == bluetooth || transport == bluetoothLE
    }

    public static func isContinuity(_ transport: UInt32) -> Bool {
        transport == continuityWired || transport == continuityWireless || transport == continuityLegacy
    }
}

public struct InputDevice: Equatable {
    public let id: UInt32
    public let uid: String
    public let name: String
    public let hasInput: Bool
    public let hasOutput: Bool
    public let isAlive: Bool
    public let transport: UInt32
    public let sampleRate: Double
    public let inputChannels: Int
    public let outputChannels: Int
    public let inputVolume: Float?

    public init(id: UInt32, uid: String, name: String, hasInput: Bool, isAlive: Bool = true,
                hasOutput: Bool = false, transport: UInt32 = Transport.unknown,
                sampleRate: Double = 0, inputChannels: Int = 0, outputChannels: Int = 0,
                inputVolume: Float? = nil) {
        self.id = id; self.uid = uid; self.name = name
        self.hasInput = hasInput; self.hasOutput = hasOutput; self.isAlive = isAlive
        self.transport = transport; self.sampleRate = sampleRate
        self.inputChannels = inputChannels; self.outputChannels = outputChannels
        self.inputVolume = inputVolume
    }

    public var isBluetooth: Bool { Transport.isBluetooth(transport) }
    public var isContinuity: Bool { Transport.isContinuity(transport) }
}

/// Version 1 stored a single blocked headset UID. Version 2 blocks every
/// Bluetooth input by default. Version 3 adds fallbacks, an allow list,
/// optional Continuity blocking, and optional input-volume lock.
public struct Configuration: Codable, Equatable {
    public var version: Int
    public var preferredInputUID: String
    public var fallbackInputUIDs: [String]
    public var allowedInputUIDs: [String]
    public var blockedInputUID: String
    public var blockBluetoothInputs: Bool
    public var blockContinuityInputs: Bool
    public var lockInputVolume: Bool
    public var lockedInputVolume: Float?
    public var notificationsEnabled: Bool

    public init(preferredInputUID: String, blockedInputUID: String = "",
                blockBluetoothInputs: Bool = true, fallbackInputUIDs: [String] = [],
                allowedInputUIDs: [String] = [], blockContinuityInputs: Bool = false,
                lockInputVolume: Bool = false, lockedInputVolume: Float? = nil,
                notificationsEnabled: Bool = true, version: Int = 3) throws {
        self.version = version
        self.preferredInputUID = preferredInputUID
        self.fallbackInputUIDs = fallbackInputUIDs
        self.allowedInputUIDs = allowedInputUIDs
        self.blockedInputUID = blockedInputUID
        self.blockBluetoothInputs = blockBluetoothInputs
        self.blockContinuityInputs = blockContinuityInputs
        self.lockInputVolume = lockInputVolume
        self.lockedInputVolume = lockedInputVolume
        self.notificationsEnabled = notificationsEnabled
        try validate()
    }

    public init(blockedInputUID: String, preferredInputUID: String) throws {
        try self.init(preferredInputUID: preferredInputUID, blockedInputUID: blockedInputUID,
                      blockBluetoothInputs: true, version: 3)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        preferredInputUID = try container.decode(String.self, forKey: .preferredInputUID)
        fallbackInputUIDs = try container.decodeIfPresent([String].self, forKey: .fallbackInputUIDs) ?? []
        allowedInputUIDs = try container.decodeIfPresent([String].self, forKey: .allowedInputUIDs) ?? []
        blockedInputUID = try container.decodeIfPresent(String.self, forKey: .blockedInputUID) ?? ""
        // Older Zone Vibe configs omit this flag. Treat them as Bluetooth-wide
        // so an upgrade does not keep protecting only one headset.
        blockBluetoothInputs = try container.decodeIfPresent(Bool.self, forKey: .blockBluetoothInputs) ?? true
        blockContinuityInputs = try container.decodeIfPresent(Bool.self, forKey: .blockContinuityInputs) ?? false
        lockInputVolume = try container.decodeIfPresent(Bool.self, forKey: .lockInputVolume) ?? false
        lockedInputVolume = try container.decodeIfPresent(Float.self, forKey: .lockedInputVolume)
        notificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        if version < 3 { version = 3 }
    }

    public func validate() throws {
        guard (1...3).contains(version), !preferredInputUID.isEmpty else {
            throw GuardError("Invalid configuration: preferred microphone UID is required.")
        }
        if !blockedInputUID.isEmpty && blockedInputUID == preferredInputUID {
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

    /// Choosing a new preferred microphone also removes it from the fallback list.
    public mutating func choosePreferred(_ uid: String) {
        preferredInputUID = uid
        fallbackInputUIDs.removeAll { $0 == uid }
        allowedInputUIDs.removeAll { $0 == uid }
    }

    /// Preferred, fallback, and explicitly allowed microphones are never restored away.
    public func isProtectedChoice(_ device: InputDevice) -> Bool {
        device.uid == preferredInputUID
            || fallbackInputUIDs.contains(device.uid)
            || allowedInputUIDs.contains(device.uid)
    }

    public func blocks(_ device: InputDevice) -> Bool {
        if isProtectedChoice(device) { return false }
        if !blockedInputUID.isEmpty && device.uid == blockedInputUID { return true }
        if blockBluetoothInputs && device.hasInput && device.isBluetooth { return true }
        return blockContinuityInputs && device.hasInput && device.isContinuity
    }

    public static func discover(in devices: [InputDevice]) throws -> Configuration {
        let builtInUID = devices.filter { $0.hasInput && $0.isAlive && $0.uid == "BuiltInMicrophoneDevice" }
        let builtInTransport = devices.filter { $0.hasInput && $0.isAlive && $0.transport == Transport.builtIn }
        let preferred = builtInUID.count == 1 ? builtInUID : builtInTransport
        guard preferred.count == 1 else {
            throw GuardError("No unique built-in microphone found. Use 'devices' and 'configure' to choose one.")
        }
        return try Configuration(preferredInputUID: preferred[0].uid)
    }
}

public struct PauseState: Codable, Equatable {
    public var paused: Bool
    public var until: Date?
    public var untilApp: String?
    public init(paused: Bool = false, until: Date? = nil, untilApp: String? = nil) {
        self.paused = paused; self.until = until; self.untilApp = untilApp
    }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        until = try container.decodeIfPresent(Date.self, forKey: .until)
        untilApp = try container.decodeIfPresent(String.self, forKey: .untilApp)
    }
    public func isPaused(at date: Date, untilAppRunning: Bool = true) -> Bool {
        guard paused else { return false }
        if let until, date >= until { return false }
        if untilApp != nil && !untilAppRunning { return false }
        return true
    }
}

public enum Decision: Equatable {
    case paused
    case unchanged
    case preferredUnavailable
    case restore(UInt32)
}

public enum Policy {
    /// Enforcement uses only the current input, pause state, and configured UIDs.
    /// Playback quality and the list of apps using a microphone are diagnosis.
    public static func decide(configuration: Configuration, pause: PauseState, now: Date,
                              current: InputDevice?, devices: [InputDevice]) -> Decision {
        if pause.isPaused(at: now) { return .paused }
        guard let current, configuration.blocks(current) else { return .unchanged }
        let candidates = [configuration.preferredInputUID] + configuration.fallbackInputUIDs
        for uid in candidates {
            if let device = devices.first(where: { $0.uid == uid && $0.hasInput && $0.isAlive }),
               !configuration.blocks(device) {
                return .restore(device.id)
            }
        }
        return .preferredUnavailable
    }
}

public enum PlaybackQuality: String, Codable, Equatable {
    case stereo
    case callMode
    case other
    case unknown

    public var label: String {
        switch self {
        case .stereo: return "Stereo"
        case .callMode: return "Call mode"
        case .other: return "Standard"
        case .unknown: return "Unknown"
        }
    }

    /// Bluetooth output quality is judged from the output device, not the headset mic.
    /// A headset mic can stay at 16 kHz while playback is still stereo.
    public static func assess(output: InputDevice?) -> PlaybackQuality {
        guard let output, output.isAlive, output.hasOutput || output.outputChannels > 0 else { return .unknown }
        guard output.isBluetooth else { return .other }
        if output.outputChannels > 0 && output.outputChannels < 2 { return .callMode }
        if output.sampleRate > 0 && output.sampleRate < 32000 { return .callMode }
        if output.outputChannels >= 2 && output.sampleRate >= 32000 { return .stereo }
        return .unknown
    }
}

public struct GuardError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}
