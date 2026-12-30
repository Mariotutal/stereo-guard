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

/// One Core Audio device, input or output.
public struct AudioDevice: Equatable {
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

    /// Core Audio exposes a Bluetooth headset as separate input and output
    /// devices whose UIDs differ only after the last colon.
    var hardwareKey: String? {
        guard isBluetooth, let colon = uid.lastIndex(of: ":") else { return nil }
        return String(uid[..<colon])
    }
}

public struct AudioSnapshot: Equatable {
    public let devices: [AudioDevice]
    public let inputID: UInt32
    public let outputID: UInt32

    public init(devices: [AudioDevice], inputID: UInt32, outputID: UInt32) {
        self.devices = devices; self.inputID = inputID; self.outputID = outputID
    }

    public var input: AudioDevice? { devices.first { $0.id == inputID } }
    public var output: AudioDevice? { devices.first { $0.id == outputID } }
}

public enum HeadsetSelection {
    /// The headset microphone for "Use Headset Microphone" and Meeting. An
    /// iPhone microphone is never a headset. The current output's own
    /// microphone wins, then its name, then any other headset.
    public static func choose(in audio: AudioSnapshot, configuration: Configuration) -> AudioDevice? {
        let candidates = audio.devices.filter {
            $0.hasInput && $0.isAlive && !$0.isContinuity
                && ($0.isBluetooth || configuration.blockedInputUIDs.contains($0.uid))
        }
        if let output = audio.output {
            if let key = output.hardwareKey, let match = candidates.first(where: { $0.hardwareKey == key }) { return match }
            if let match = candidates.first(where: { $0.uid == output.uid || $0.name == output.name }) { return match }
        }
        return candidates.first
    }
}
