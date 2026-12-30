import Foundation

struct MenuShortcut: Codable, Equatable {
    var keyCode: UInt32
    var control: Bool
    var option: Bool
    var command: Bool
    var shift: Bool

    init(keyCode: UInt32, control: Bool = true, option: Bool = true, command: Bool = true, shift: Bool = false) {
        self.keyCode = keyCode; self.control = control; self.option = option
        self.command = command; self.shift = shift
    }

    var label: String {
        var parts: [String] = []
        if control { parts.append("Control") }
        if option { parts.append("Option") }
        if shift { parts.append("Shift") }
        if command { parts.append("Command") }
        parts.append(Self.keyName(keyCode))
        return parts.joined(separator: "-")
    }

    static func keyName(_ keyCode: UInt32) -> String {
        let names: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U",
            34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
        ]
        return names[keyCode] ?? "Key \(keyCode)"
    }
}

struct MenuSettings: Codable, Equatable {
    var pauseShortcut: MenuShortcut
    var headsetShortcut: MenuShortcut
    var deviceShortcuts: [String: MenuShortcut]
    var menuLoginEnabled: Bool

    init(pauseShortcut: MenuShortcut = MenuShortcut(keyCode: 35),
         headsetShortcut: MenuShortcut = MenuShortcut(keyCode: 4),
         deviceShortcuts: [String: MenuShortcut] = [:],
         menuLoginEnabled: Bool = true) {
        self.pauseShortcut = pauseShortcut
        self.headsetShortcut = headsetShortcut
        self.deviceShortcuts = deviceShortcuts
        self.menuLoginEnabled = menuLoginEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pauseShortcut = try container.decodeIfPresent(MenuShortcut.self, forKey: .pauseShortcut) ?? MenuShortcut(keyCode: 35)
        headsetShortcut = try container.decodeIfPresent(MenuShortcut.self, forKey: .headsetShortcut) ?? MenuShortcut(keyCode: 4)
        deviceShortcuts = try container.decodeIfPresent([String: MenuShortcut].self, forKey: .deviceShortcuts) ?? [:]
        menuLoginEnabled = try container.decodeIfPresent(Bool.self, forKey: .menuLoginEnabled) ?? true
    }
}

enum MenuSettingsStore {
    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/StereoGuard/menu-settings.json")
    }

    static func load() -> MenuSettings {
        (try? JSONDecoder().decode(MenuSettings.self, from: Data(contentsOf: url))) ?? MenuSettings()
    }

    static func save(_ settings: MenuSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(settings).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
