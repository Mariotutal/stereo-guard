import Carbon
import Foundation

/// Global shortcuts. These use Carbon hot keys, so they do not need
/// Accessibility permission.
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    private var pauseRef: EventHotKeyRef?
    private var headsetRef: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onPauseToggle: (() -> Void)?
    var onUseHeadset: (() -> Void)?

    func start() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let userData, let event else { return noErr }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue()
            var identifier = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            DispatchQueue.main.async {
                if identifier.id == 1 { center.onPauseToggle?() }
                if identifier.id == 2 { center.onUseHeadset?() }
            }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)

        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        let pauseID = EventHotKeyID(signature: OSType(0x53477564), id: 1) // 'SGud'
        let headsetID = EventHotKeyID(signature: OSType(0x53477564), id: 2)
        let pauseStatus = RegisterEventHotKey(UInt32(kVK_ANSI_P), modifiers, pauseID, GetApplicationEventTarget(), 0, &pauseRef)
        let headsetStatus = RegisterEventHotKey(UInt32(kVK_ANSI_H), modifiers, headsetID, GetApplicationEventTarget(), 0, &headsetRef)
        if pauseStatus != noErr {
            NSLog("Stereo Guard could not register the pause shortcut.")
        }
        if headsetStatus != noErr {
            NSLog("Stereo Guard could not register the headset shortcut.")
        }
    }
}
