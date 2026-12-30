import Carbon
import Foundation

/// Global shortcuts. These use Carbon hot keys, so they do not need
/// Accessibility permission.
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private var deviceNames: [UInt32: String] = [:]
    var onPauseToggle: (() -> Void)?
    var onUseHeadset: (() -> Void)?
    var onDeviceToggle: ((String) -> Void)?

    func start() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let userData, let event else { return noErr }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
            var identifier = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            DispatchQueue.main.async { center.handle(identifier.id) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        reload(MenuSettingsStore.load())
    }

    func reload(_ settings: MenuSettings) {
        for ref in refs { if let ref { UnregisterEventHotKey(ref) } }
        refs.removeAll()
        deviceNames.removeAll()
        register(settings.pauseShortcut, id: 1)
        register(settings.headsetShortcut, id: 2)
        var nextID: UInt32 = 10
        for (name, shortcut) in settings.deviceShortcuts.sorted(by: { $0.key < $1.key }) {
            deviceNames[nextID] = name
            register(shortcut, id: nextID)
            nextID += 1
        }
    }

    private func handle(_ id: UInt32) {
        if id == 1 { onPauseToggle?() }
        if id == 2 { onUseHeadset?() }
        if let name = deviceNames[id] { onDeviceToggle?(name) }
    }

    private func register(_ shortcut: MenuShortcut, id: UInt32) {
        var modifiers: UInt32 = 0
        if shortcut.control { modifiers |= UInt32(controlKey) }
        if shortcut.option { modifiers |= UInt32(optionKey) }
        if shortcut.command { modifiers |= UInt32(cmdKey) }
        if shortcut.shift { modifiers |= UInt32(shiftKey) }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x53477564), id: id)
        let status = RegisterEventHotKey(shortcut.keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status != noErr {
            NSLog("Stereo Guard could not register shortcut \(shortcut.label).")
        }
        refs.append(ref)
    }
}
