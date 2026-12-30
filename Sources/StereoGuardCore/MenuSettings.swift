import Foundation

public struct MenuShortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var control: Bool
    public var option: Bool
    public var command: Bool
    public var shift: Bool

    public init(keyCode: UInt32, control: Bool = true, option: Bool = true, command: Bool = true, shift: Bool = false) {
        self.keyCode = keyCode; self.control = control; self.option = option
        self.command = command; self.shift = shift
    }

    public static let defaultPause = MenuShortcut(keyCode: 35)
    public static let defaultHeadset = MenuShortcut(keyCode: 4)

    public var label: String {
        var parts: [String] = []
        if control { parts.append("Control") }
        if option { parts.append("Option") }
        if shift { parts.append("Shift") }
        if command { parts.append("Command") }
        parts.append(Self.keyNames[keyCode] ?? "Key \(keyCode)")
        return parts.joined(separator: "-")
    }

    /// The character a menu item can show, or nil for keys menus cannot display simply.
    public var menuCharacter: String? {
        guard let name = Self.keyNames[keyCode], name.count == 1 else { return nil }
        return name.lowercased()
    }

    private static let keyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U",
        34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        24: "=", 27: "-", 30: "]", 33: "[", 39: "'", 41: ";", 42: "\\", 43: ",", 44: "/", 47: ".", 50: "`",
        36: "Return", 48: "Tab", 49: "Space", 51: "Delete", 53: "Escape",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
        123: "Left Arrow", 124: "Right Arrow", 125: "Down Arrow", 126: "Up Arrow",
    ]
}

/// Settings that belong to the menu app: shortcuts and opening at login.
public struct MenuSettings: Codable, Equatable, Sendable {
    public var pauseShortcut: MenuShortcut
    public var headsetShortcut: MenuShortcut
    /// Keyed by the opaque Bluetooth device ID. Entries saved by 0.7.0 use the
    /// device name and keep working until they are changed.
    public var deviceShortcuts: [String: MenuShortcut]
    /// The user's choice, and the only truth about it. The 0.7.0 installer
    /// recreated the login item after the user turned it off, so the existence
    /// of the item says nothing.
    public var menuLoginEnabled: Bool

    public init(pauseShortcut: MenuShortcut = .defaultPause, headsetShortcut: MenuShortcut = .defaultHeadset,
                deviceShortcuts: [String: MenuShortcut] = [:], menuLoginEnabled: Bool = true) {
        self.pauseShortcut = pauseShortcut
        self.headsetShortcut = headsetShortcut
        self.deviceShortcuts = deviceShortcuts
        self.menuLoginEnabled = menuLoginEnabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pauseShortcut = try container.decodeIfPresent(MenuShortcut.self, forKey: .pauseShortcut) ?? .defaultPause
        headsetShortcut = try container.decodeIfPresent(MenuShortcut.self, forKey: .headsetShortcut) ?? .defaultHeadset
        deviceShortcuts = try container.decodeIfPresent([String: MenuShortcut].self, forKey: .deviceShortcuts) ?? [:]
        menuLoginEnabled = try container.decodeIfPresent(Bool.self, forKey: .menuLoginEnabled) ?? true
    }

    public func shortcut(for device: StatusBluetooth) -> MenuShortcut? {
        deviceShortcuts[device.id] ?? deviceShortcuts[device.name]
    }

    public mutating func setShortcut(_ shortcut: MenuShortcut?, for device: StatusBluetooth) {
        deviceShortcuts[device.name] = nil
        deviceShortcuts[device.id] = shortcut
    }

    /// Who already uses this combination, other than `owner`.
    public func conflict(with shortcut: MenuShortcut, owner: ShortcutOwner, deviceNames: [String: String]) -> String? {
        if owner != .pause, pauseShortcut == shortcut { return "Pause or resume" }
        if owner != .headset, headsetShortcut == shortcut { return "Use headset microphone" }
        for (key, value) in deviceShortcuts.sorted(by: { $0.key < $1.key }) where value == shortcut {
            if case .device(let device) = owner, key == device.id || key == device.name { continue }
            return deviceNames[key] ?? "Another Bluetooth device"
        }
        return nil
    }
}

public enum ShortcutOwner: Equatable {
    case pause
    case headset
    case device(StatusBluetooth)
}
