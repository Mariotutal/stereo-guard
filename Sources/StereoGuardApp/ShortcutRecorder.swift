import AppKit
import StereoGuardCore

@MainActor
enum ShortcutRecorder {
    enum Outcome {
        case cancelled
        case reset
        case recorded(MenuShortcut)
    }

    /// `resetTitle` names the button that clears or restores the shortcut.
    static func record(title: String, resetTitle: String?) -> Outcome {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Press the new shortcut, including Control, Option, or Command. Press Escape to cancel."
        alert.addButton(withTitle: "Cancel")
        if let resetTitle { alert.addButton(withTitle: resetTitle) }
        var captured: MenuShortcut?
        HotkeyCenter.shared.suspend()
        defer { HotkeyCenter.shared.reload() }
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let shortcut = MenuShortcut(keyCode: UInt32(event.keyCode), control: flags.contains(.control),
                                        option: flags.contains(.option), command: flags.contains(.command),
                                        shift: flags.contains(.shift))
            if shortcut.control || shortcut.option || shortcut.command {
                captured = shortcut
                NSApp.stopModal()
            } else if event.keyCode == 53 {
                NSApp.stopModal()
            }
            return nil
        }
        let response = alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let captured { return .recorded(captured) }
        return response == .alertSecondButtonReturn ? .reset : .cancelled
    }
}
