import CryptoKit
import Foundation

/// A microphone Stereo Guard has seen before. Saved devices stay visible after
/// they disconnect, so a preferred or fallback choice does not disappear.
public struct KnownDevice: Codable, Equatable {
    public var name: String
    public var uid: String
    public var bluetooth: Bool
    public var continuity: Bool

    public init(name: String, uid: String, bluetooth: Bool, continuity: Bool) {
        self.name = name; self.uid = uid; self.bluetooth = bluetooth; self.continuity = continuity
    }

    public init(_ device: AudioDevice) {
        self.init(name: device.name, uid: device.uid, bluetooth: device.isBluetooth, continuity: device.isContinuity)
    }
}

/// The last Bluetooth device that playback went through. The UID stays in this
/// file and is never shown.
public struct LastAudioDevice: Codable, Equatable {
    public var name: String
    public var uid: String?
    public init(name: String, uid: String? = nil) { self.name = name; self.uid = uid }

    public init?(output: AudioDevice?) {
        guard let output, output.isBluetooth, output.isAlive else { return nil }
        self.init(name: output.name, uid: output.uid)
    }
}

public enum DeviceMemory {
    public static func remember(live: [KnownDevice], previous: [KnownDevice]) -> [KnownDevice] {
        var byUID: [String: KnownDevice] = [:]
        for device in previous + live { byUID[device.uid] = device }
        return byUID.values.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.uid < $1.uid : order == .orderedAscending
        }
    }

    public static func merge(live: [StatusInput], remembered: [KnownDevice], configuration: Configuration?) -> [StatusInput] {
        let liveUIDs = Set(live.map(\.uid))
        return live + remembered.compactMap { device in
            guard !liveUIDs.contains(device.uid) else { return nil }
            let chosen = configuration.map { $0.isChosen(device.uid) || $0.blockedInputUIDs.contains(device.uid) } ?? false
            guard chosen || device.bluetooth || device.continuity else { return nil }
            return StatusInput(name: device.name, uid: device.uid, bluetooth: device.bluetooth,
                               continuity: device.continuity, current: false,
                               allowed: configuration?.allowedInputUIDs.contains(device.uid) ?? false, available: false)
        }
    }
}

/// A user-facing Bluetooth device. `id` is opaque; the hardware address stays
/// inside the helper.
public struct StatusBluetooth: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var connected: Bool
    public var audio: Bool

    public init(id: String, name: String, connected: Bool, audio: Bool) {
        self.id = id; self.name = name; self.connected = connected; self.audio = audio
    }
}

public enum BluetoothTarget: Equatable, Sendable {
    case name(String)
    case id(String)
}

public struct BluetoothDevice: Equatable {
    public var name: String
    public var address: String
    public var connected: Bool
    public var isAudio: Bool

    public init(name: String, address: String, connected: Bool, isAudio: Bool) {
        self.name = name; self.address = address; self.connected = connected; self.isAudio = isAudio
    }

    /// Stable across renames and reconnects, and does not reveal the address.
    public var id: String {
        let digest = SHA256.hash(data: Data("stereoguard:\(Self.normalize(address))".utf8))
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    public var status: StatusBluetooth { StatusBluetooth(id: id, name: name, connected: connected, audio: isAudio) }

    static func normalize(_ text: String) -> String {
        text.lowercased().filter(\.isHexDigit)
    }

    /// Core Audio Bluetooth UIDs start with the hardware address.
    func matches(audioUID: String) -> Bool {
        let key = Self.normalize(address)
        guard key.count == 12 else { return false }
        let prefix = audioUID.prefix { $0.isHexDigit || $0 == "-" || $0 == ":" }
        return Self.normalize(String(prefix)).hasPrefix(key)
    }
}

public enum BluetoothCatalog {
    /// Parses `system_profiler -json SPBluetoothDataType`. The JSON keys do not
    /// change with the Mac's language; the plain-text report does.
    public static func parse(_ data: Data) throws -> [BluetoothDevice] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else {
            throw GuardError("macOS did not return a readable Bluetooth device list.")
        }
        var byAddress: [String: BluetoothDevice] = [:]
        for section in sections {
            for (key, connected) in [("device_not_connected", false), ("device_connected", true)] {
                for entry in section[key] as? [[String: Any]] ?? [] {
                    for (name, value) in entry {
                        guard let details = value as? [String: Any],
                              let address = details["device_address"] as? String, !address.isEmpty else { continue }
                        byAddress[address] = BluetoothDevice(name: name, address: address, connected: connected,
                                                             isAudio: isAudio(details))
                    }
                }
            }
        }
        return byAddress.values.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    private static func isAudio(_ details: [String: Any]) -> Bool {
        let type = (details["device_minorType"] as? String ?? "").lowercased()
        if ["headset", "headphone", "speaker", "audio", "handsfree"].contains(where: type.contains) { return true }
        let services = details["device_services"] as? String ?? ""
        return services.contains("A2DP") || services.contains("HFP")
    }

    public static func find(_ target: BluetoothTarget, in devices: [BluetoothDevice]) throws -> BluetoothDevice {
        switch target {
        case .id(let id):
            guard let match = devices.first(where: { $0.id == id }) else {
                throw GuardError("That Bluetooth device is no longer paired.")
            }
            return match
        case .name(let name):
            let matches = devices.filter { $0.name == name }
            guard let match = matches.first else { throw GuardError("No paired Bluetooth device named \(name).") }
            guard matches.count == 1 else {
                throw GuardError("More than one paired device is named \(name). Use --id with an ID from 'micguard bluetooth'.")
            }
            return match
        }
    }

    public static func find(_ last: LastAudioDevice, in devices: [BluetoothDevice]) throws -> BluetoothDevice {
        if let uid = last.uid, let match = devices.first(where: { $0.matches(audioUID: uid) }) { return match }
        return try find(.name(last.name), in: devices)
    }
}
