import Foundation

/// Core Audio transport type codes. Stereo Guard treats both Bluetooth Classic
/// and Bluetooth LE headsets as the same playback-quality problem.
public enum Transport {
    public static let unknown: UInt32 = 0
    public static let builtIn: UInt32 = 0x626c746e // 'bltn'
    public static let bluetooth: UInt32 = 0x626c7565 // 'blue'
    public static let bluetoothLE: UInt32 = 0x626c6561 // 'blea'
    public static let usb: UInt32 = 0x75736220 // 'usb '

    public static func isBluetooth(_ transport: UInt32) -> Bool {
        transport == bluetooth || transport == bluetoothLE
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

    public init(id: UInt32, uid: String, name: String, hasInput: Bool, isAlive: Bool = true,
                hasOutput: Bool = false, transport: UInt32 = Transport.unknown,
                sampleRate: Double = 0, inputChannels: Int = 0, outputChannels: Int = 0) {
        self.id = id; self.uid = uid; self.name = name
        self.hasInput = hasInput; self.hasOutput = hasOutput; self.isAlive = isAlive
        self.transport = transport; self.sampleRate = sampleRate
        self.inputChannels = inputChannels; self.outputChannels = outputChannels
    }

    public var isBluetooth: Bool { Transport.isBluetooth(transport) }
}

/// Version 1 stored a single blocked headset UID. Version 2 blocks every
/// Bluetooth input by default, and still accepts an extra explicit UID.
public struct Configuration: Codable, Equatable {
    public var version: Int
    public let preferredInputUID: String
    public let blockedInputUID: String
    public let blockBluetoothInputs: Bool

    public init(preferredInputUID: String, blockedInputUID: String = "",
                blockBluetoothInputs: Bool = true, version: Int = 2) throws {
        self.version = version
        self.preferredInputUID = preferredInputUID
        self.blockedInputUID = blockedInputUID
        self.blockBluetoothInputs = blockBluetoothInputs
        try validate()
    }

    public init(blockedInputUID: String, preferredInputUID: String) throws {
        try self.init(preferredInputUID: preferredInputUID, blockedInputUID: blockedInputUID,
                      blockBluetoothInputs: true, version: 2)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        preferredInputUID = try container.decode(String.self, forKey: .preferredInputUID)
        blockedInputUID = try container.decodeIfPresent(String.self, forKey: .blockedInputUID) ?? ""
        // Older Zone Vibe configs omit this flag. Treat them as Bluetooth-wide
        // so an upgrade does not keep protecting only one headset.
        blockBluetoothInputs = try container.decodeIfPresent(Bool.self, forKey: .blockBluetoothInputs) ?? true
        if version == 1 { version = 2 }
    }

    public func validate() throws {
        guard (version == 1 || version == 2), !preferredInputUID.isEmpty else {
            throw GuardError("Invalid configuration: preferred microphone UID is required.")
        }
        if !blockedInputUID.isEmpty && blockedInputUID == preferredInputUID {
            throw GuardError("Invalid configuration: preferred and blocked microphones must be different.")
        }
        if !blockBluetoothInputs && blockedInputUID.isEmpty {
            throw GuardError("Invalid configuration: block Bluetooth inputs or provide a blocked microphone UID.")
        }
    }

    public func blocks(_ device: InputDevice) -> Bool {
        if !blockedInputUID.isEmpty && device.uid == blockedInputUID { return true }
        return blockBluetoothInputs && device.hasInput && device.isBluetooth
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
    public init(paused: Bool = false, until: Date? = nil) { self.paused = paused; self.until = until }
    public func isPaused(at date: Date) -> Bool { paused && (until.map { date < $0 } ?? true) }
}

public enum Decision: Equatable {
    case paused
    case unchanged
    case preferredUnavailable
    case restore(UInt32)
}

public enum Policy {
    /// Enforcement uses only the current input, pause state, and preferred UID.
    /// Playback quality and the list of apps using a microphone are diagnosis.
    public static func decide(configuration: Configuration, pause: PauseState, now: Date,
                              current: InputDevice?, devices: [InputDevice]) -> Decision {
        if pause.isPaused(at: now) { return .paused }
        guard let current, configuration.blocks(current) else { return .unchanged }
        guard let preferred = devices.first(where: {
            $0.uid == configuration.preferredInputUID && $0.hasInput && $0.isAlive
        }) else { return .preferredUnavailable }
        return .restore(preferred.id)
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
