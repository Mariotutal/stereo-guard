import Carbon
import Foundation
import StereoGuardCore

/// Global shortcuts. These use Carbon hot keys, so they do not need
/// Accessibility permission.
@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var commands: [UInt32: Command] = [:]
    /// Labels macOS refused, usually because another app owns the combination.
    private(set) var refused: [String] = []

    func start() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return noErr }
            var identifier = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            let id = identifier.id
            Task { @MainActor in HotkeyCenter.shared.handle(id) }
            return noErr
        }, 1, &spec, nil, &handler)
        reload()
    }

    /// Off while a new shortcut is recorded, so pressing the old one does not run it.
    func suspend() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        commands.removeAll()
        refused.removeAll()
    }

    func reload() {
        suspend()
        let settings = MenuSettingsStore.load()
        register(settings.pauseShortcut, .togglePause)
        register(settings.headsetShortcut, .useHeadset)
        for (key, shortcut) in settings.deviceShortcuts.sorted(by: { $0.key < $1.key }) {
            register(shortcut, .toggleConnection(Self.target(for: key)))
        }
    }

    /// Device IDs are twelve lowercase hex digits. 0.7.0 saved device names.
    private static func target(for key: String) -> BluetoothTarget {
        key.count == 12 && key.allSatisfy { "0123456789abcdef".contains($0) } ? .id(key) : .name(key)
    }

    private func handle(_ id: UInt32) {
        if let command = commands[id] { CommandCenter.shared.perform(command) }
    }

    private func register(_ shortcut: MenuShortcut, _ command: Command) {
        var modifiers: UInt32 = 0
        if shortcut.control { modifiers |= UInt32(controlKey) }
        if shortcut.option { modifiers |= UInt32(optionKey) }
        if shortcut.command { modifiers |= UInt32(cmdKey) }
        if shortcut.shift { modifiers |= UInt32(shiftKey) }
        let id = UInt32(commands.count + 1)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x53477564), id: id)
        guard RegisterEventHotKey(shortcut.keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref else {
            refused.append(shortcut.label)
            return
        }
        commands[id] = command
        refs.append(ref)
    }
}
