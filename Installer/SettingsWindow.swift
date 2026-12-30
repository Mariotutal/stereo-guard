import AppKit
import Foundation

/// Settings window for the less common choices. The menu bar remains the
/// everyday control. This window only asks the helper to change settings.
final class SettingsWindowController: NSWindowController {
    private let helper: URL
    private var report: [String: Any] = [:]
    private let stack = NSStackView()

    init(helper: URL) {
        self.helper = helper
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Stereo Guard Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let document = SettingsDocumentView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scroll.documentView = document
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        window.contentView = scroll
    }

    required init?(coder: NSCoder) { nil }

    private final class SettingsDocumentView: NSView {
        override var isFlipped: Bool { true }
    }

    func show(report: [String: Any]) {
        self.report = report
        rebuild()
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        addHeading("Protection")
        addLabel("Preferred microphone: \(preferredName())")
        addToggle("Block Bluetooth headset microphones", on: report["blockBluetooth"] as? Bool ?? true,
                  action: #selector(toggleBluetooth))
        addToggle("Block iPhone Continuity microphone", on: report["blockContinuity"] as? Bool ?? false,
                  action: #selector(toggleContinuity))
        addToggle("Lock preferred microphone volume", on: report["lockInputVolume"] as? Bool ?? false,
                  action: #selector(toggleVolume))
        addToggle("Show notices", on: report["notifications"] as? Bool ?? true,
                  action: #selector(toggleNotifications))
        addToggle("Open the menu at login", on: MenuLogin.isEnabled,
                  action: #selector(toggleMenuLogin))
        let settings = MenuSettingsStore.load()
        addHeading("Shortcuts")
        addLabel("\(settings.pauseShortcut.label) pauses or resumes protection.")
        addButton("Change pause shortcut", action: #selector(changePauseShortcut))
        addLabel("\(settings.headsetShortcut.label) uses the headset microphone.")
        addButton("Change headset shortcut", action: #selector(changeHeadsetShortcut))
        addHeading("Shortcuts app and AppleScript")
        addLabel("stereoguard://pause")
        addLabel("stereoguard://resume")
        addLabel("stereoguard://listening")
        addLabel("stereoguard://meeting")
        addLabel("stereoguard://use-headset")
        addLabel("tell application \"Stereo Guard\" to pause protection")
        addLabel("tell application \"Stereo Guard\" to start listening")
        addLabel("tell application \"Stereo Guard\" to start meeting")
        addHeading("Bluetooth devices")
        let devices = report["bluetoothDevices"] as? [[String: Any]] ?? []
        if devices.isEmpty {
            addLabel("No paired Bluetooth devices reported.")
        }
        for device in devices {
            let name = device["name"] as? String ?? "Device"
            let connected = device["connected"] as? Bool ?? false
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 8
            let label = NSTextField(labelWithString: "\(name) — \(connected ? "Connected" : "Not connected")")
            let button = NSButton(title: connected ? "Disconnect" : "Connect", target: self,
                                  action: connected ? #selector(disconnectDevice(_:)) : #selector(connectDevice(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(name)
            let shortcutTitle = settings.deviceShortcuts[name]?.label ?? "Set shortcut"
            let shortcut = NSButton(title: shortcutTitle, target: self, action: #selector(changeDeviceShortcut(_:)))
            shortcut.identifier = NSUserInterfaceItemIdentifier(name)
            row.addArrangedSubview(label)
            row.addArrangedSubview(button)
            row.addArrangedSubview(shortcut)
            stack.addArrangedSubview(row)
        }
    }

    private func preferredName() -> String {
        let preferred = report["preferredUID"] as? String ?? ""
        let inputs = report["inputs"] as? [[String: Any]] ?? []
        return inputs.first(where: { ($0["uid"] as? String) == preferred })?["name"] as? String ?? "Unavailable"
    }

    private func addHeading(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(label)
    }

    private func addLabel(_ text: String) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = 410
        stack.addArrangedSubview(label)
    }

    private func addToggle(_ title: String, on: Bool, action: Selector) {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.state = on ? .on : .off
        stack.addArrangedSubview(button)
    }

    private func addButton(_ title: String, action: Selector) {
        stack.addArrangedSubview(NSButton(title: title, target: self, action: action))
    }

    @objc private func toggleBluetooth() {
        let blocked = report["blockBluetooth"] as? Bool ?? true
        run(["configure", blocked ? "--allow-bluetooth" : "--block-bluetooth"])
    }
    @objc private func toggleContinuity() {
        let blocked = report["blockContinuity"] as? Bool ?? false
        run(["configure", blocked ? "--allow-continuity" : "--block-continuity"])
    }
    @objc private func toggleVolume() {
        let locked = report["lockInputVolume"] as? Bool ?? false
        run(locked ? ["configure", "--unlock-input-volume"] : ["configure", "--lock-input-volume", "current"])
    }
    @objc private func toggleNotifications() {
        let on = report["notifications"] as? Bool ?? true
        run(["configure", on ? "--no-notifications" : "--notifications"])
    }
    @objc private func toggleMenuLogin() {
        do {
            try MenuLogin.setEnabled(!MenuLogin.isEnabled)
            var settings = MenuSettingsStore.load()
            settings.menuLoginEnabled = MenuLogin.isEnabled
            MenuSettingsStore.save(settings)
            rebuild()
        } catch {
            present(error.localizedDescription)
        }
    }
    @objc private func changePauseShortcut() {
        guard let shortcut = ShortcutRecorder.record(title: "Pause shortcut") else { return }
        var settings = MenuSettingsStore.load()
        settings.pauseShortcut = shortcut
        MenuSettingsStore.save(settings)
        HotkeyCenter.shared.reload(settings)
        rebuild()
    }
    @objc private func changeHeadsetShortcut() {
        guard let shortcut = ShortcutRecorder.record(title: "Headset shortcut") else { return }
        var settings = MenuSettingsStore.load()
        settings.headsetShortcut = shortcut
        MenuSettingsStore.save(settings)
        HotkeyCenter.shared.reload(settings)
        rebuild()
    }
    @objc private func changeDeviceShortcut(_ sender: NSButton) {
        guard let name = sender.identifier?.rawValue,
              let shortcut = ShortcutRecorder.record(title: "Shortcut for \(name)") else { return }
        var settings = MenuSettingsStore.load()
        settings.deviceShortcuts[name] = shortcut
        MenuSettingsStore.save(settings)
        HotkeyCenter.shared.reload(settings)
        rebuild()
    }
    @objc private func connectDevice(_ sender: NSButton) {
        guard let name = sender.identifier?.rawValue else { return }
        run(["connect", "--name", name])
    }
    @objc private func disconnectDevice(_ sender: NSButton) {
        guard let name = sender.identifier?.rawValue else { return }
        run(["disconnect", "--name", name])
    }

    private func run(_ arguments: [String]) {
        let helper = self.helper
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = helper
            process.arguments = arguments
            let errorPipe = Pipe()
            process.standardOutput = Pipe()
            process.standardError = errorPipe
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    let message = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    DispatchQueue.main.async { self?.present(message) }
                    return
                }
            } catch {
                DispatchQueue.main.async { self?.present(error.localizedDescription) }
                return
            }
            self?.refreshReport()
        }
    }

    private func refreshReport() {
        let helper = self.helper
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let process = Process()
            process.executableURL = helper
            process.arguments = ["status", "--json"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    DispatchQueue.main.async {
                        self?.report = object
                        self?.rebuild()
                    }
                }
            } catch { return }
        }
    }

    private func present(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Stereo Guard could not complete that action"
        alert.informativeText = message.isEmpty ? "The helper did not finish that change." : message
        alert.runModal()
    }
}
