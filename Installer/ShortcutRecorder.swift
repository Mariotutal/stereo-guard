import AppKit
import Foundation

enum ShortcutRecorder {
    static func record(title: String) -> MenuShortcut? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Press the new shortcut, including Control, Option, or Command."
        alert.addButton(withTitle: "Cancel")
        var captured: MenuShortcut?
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let shortcut = MenuShortcut(
                keyCode: UInt32(event.keyCode),
                control: flags.contains(.control),
                option: flags.contains(.option),
                command: flags.contains(.command),
                shift: flags.contains(.shift)
            )
            if shortcut.control || shortcut.option || shortcut.command {
                captured = shortcut
                NSApp.stopModal()
            }
            return nil
        }
        alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
        return captured
    }
}
