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
}

public enum DeviceMemory {
    public static func remember(live: [KnownDevice], previous: [KnownDevice]) -> [KnownDevice] {
        var byUID: [String: KnownDevice] = [:]
        for device in previous { byUID[device.uid] = device }
        for device in live { byUID[device.uid] = device }
        return byUID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func merge(live: [StatusInput], remembered: [KnownDevice],
                             preferredUID: String, fallbackUIDs: [String], allowedUIDs: [String]) -> [StatusInput] {
        var inputs = live
        let liveUIDs = Set(live.map(\.uid))
        let interesting = Set([preferredUID] + fallbackUIDs + allowedUIDs)
        for device in remembered where !liveUIDs.contains(device.uid) {
            guard interesting.contains(device.uid) || device.bluetooth || device.continuity else { continue }
            inputs.append(StatusInput(name: device.name, uid: device.uid, bluetooth: device.bluetooth,
                                      continuity: device.continuity, current: false,
                                      allowed: allowedUIDs.contains(device.uid), available: false))
        }
        return inputs
    }
}

/// User-facing Bluetooth device. The hardware address stays inside the helper.
public struct StatusBluetooth: Codable, Equatable {
    public var name: String
    public var connected: Bool
    public var audio: Bool

    public init(name: String, connected: Bool, audio: Bool) {
        self.name = name; self.connected = connected; self.audio = audio
    }
}

public struct BluetoothDevice: Equatable {
    public var name: String
    public var address: String
    public var connected: Bool
    public var minorType: String

    public init(name: String, address: String, connected: Bool, minorType: String) {
        self.name = name; self.address = address; self.connected = connected; self.minorType = minorType
    }

    public var isAudio: Bool {
        let type = minorType.lowercased()
        return type.contains("headset") || type.contains("headphones") || type.contains("speaker")
            || type.contains("audio")
    }
}

public enum BluetoothCatalog {
    /// Parse `system_profiler SPBluetoothDataType`. Addresses are kept for the
    /// helper and are never copied into user-facing status text.
    public static func parse(_ text: String) -> [BluetoothDevice] {
        var devices: [BluetoothDevice] = []
        var sectionConnected: Bool?
        var currentName: String?
        var currentAddress = ""
        var currentType = ""

        func flush() {
            guard let name = currentName, !name.isEmpty else { return }
            devices.append(BluetoothDevice(name: name, address: currentAddress,
                                           connected: sectionConnected ?? false, minorType: currentType))
            currentName = nil
            currentAddress = ""
            currentType = ""
        }

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "Connected:" { flush(); sectionConnected = true; continue }
            if trimmed == "Not Connected:" { flush(); sectionConnected = false; continue }
            if sectionConnected == nil { continue }
            let indent = line.prefix(while: { $0 == " " }).count
            if indent >= 10 && trimmed.hasSuffix(":") && !trimmed.contains(": ") {
                flush()
                currentName = String(trimmed.dropLast())
                continue
            }
            if trimmed.hasPrefix("Address:") {
                currentAddress = trimmed.replacingOccurrences(of: "Address:", with: "").trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("Minor Type:") {
                currentType = trimmed.replacingOccurrences(of: "Minor Type:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        flush()
        var unique: [String: BluetoothDevice] = [:]
        for device in devices {
            if let existing = unique[device.name], existing.connected && !device.connected { continue }
            unique[device.name] = device
        }
        return unique.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
