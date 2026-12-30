import AppKit
import StereoGuardCore

/// Settings window for the less common choices. The menu bar remains the
/// everyday control. It shows StatusModel and sends Commands, like the menu.
@MainActor
final class SettingsWindowController: NSWindowController {
    private let model = StatusModel.shared
    private let commands = CommandCenter.shared
    private let stack = NSStackView()
    private var shown: StatusReport?

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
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
        model.onReport { [weak self] report in
            guard let self, self.window?.isVisible == true, self.shown != report else { return }
            self.rebuild()
        }
        model.onBluetooth { [weak self] in
            if self?.window?.isVisible == true { self?.rebuild() }
        }
    }

    required init?(coder: NSCoder) { nil }

    private final class SettingsDocumentView: NSView {
        override var isFlipped: Bool { true }
    }

    func show() {
        model.refresh()
        model.refreshBluetooth()
        rebuild()
        if window?.isVisible != true { window?.center() }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func rebuild() {
        let report = model.report
        shown = report
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        addHeading("Protection")
        if let problem = report.protectionProblem { addLabel(problem) }
        // Until the versions match, these choices would be refused anyway.
        let editable = report.protection != .needsUpdate && report.protection != .notInstalled
        let preferred = report.inputs.first { $0.uid == report.preferredUID }?.name ?? "Unavailable"
        addLabel("Preferred microphone: \(preferred)")
        addToggle("Block Bluetooth headset microphones", report.blockBluetooth, editable, #selector(setBluetooth(_:)))
        addToggle("Block iPhone Continuity microphone", report.blockContinuity, editable, #selector(setContinuity(_:)))
        addToggle("Lock preferred microphone volume", report.lockInputVolume, editable, #selector(setVolume(_:)))
        addToggle("Show notices", report.notifications, editable, #selector(setNotifications(_:)))

        let settings = MenuSettingsStore.load()
        addToggle("Open the menu at login", settings.menuLoginEnabled, true, #selector(setMenuLogin(_:)))
        addHeading("Shortcuts")
        addLabel("\(settings.pauseShortcut.label) pauses or resumes protection.")
        addButton("Change pause shortcut", #selector(changePauseShortcut))
        addLabel("\(settings.headsetShortcut.label) uses the headset microphone.")
        addButton("Change headset shortcut", #selector(changeHeadsetShortcut))
        let refused = HotkeyCenter.shared.refused
        if !refused.isEmpty { addLabel("macOS did not accept \(refused.joined(separator: ", ")). Another app may be using it.") }

        addHeading("Automation")
        addLabel("Shortcuts can open these links, and so can other apps on this Mac:")
        for action in ["pause", "resume", "listening", "meeting", "use-headset", "reconnect", "settings",
                       "connect?name=NAME", "disconnect?name=NAME"] {
            addLabel("stereoguard://\(action)")
        }
        addLabel("AppleScript: tell application \"Stereo Guard\" to start listening")

        addHeading("Bluetooth devices")
        if model.bluetooth.isEmpty { addLabel(model.bluetoothProblem ?? "No paired Bluetooth devices reported.") }
        for (index, device) in model.bluetooth.enumerated() {
            let label = NSTextField(labelWithString: "\(device.name) — \(device.connected ? "Connected" : "Not connected")")
            let connect = NSButton(title: device.connected ? "Disconnect" : "Connect", target: self, action: #selector(changeConnection(_:)))
            let shortcut = NSButton(title: settings.shortcut(for: device)?.label ?? "Set shortcut", target: self,
                                    action: #selector(changeDeviceShortcut(_:)))
            connect.tag = index
            shortcut.tag = index
            let row = NSStackView(views: [label, connect, shortcut])
            row.orientation = .horizontal
            row.spacing = 8
            stack.addArrangedSubview(row)
            // A long device name is shortened instead of pushing the buttons out.
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = device.name
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            row.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, constant: -32).isActive = true
        }
    }

    private func addHeading(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        stack.addArrangedSubview(label)
    }

    private func addLabel(_ text: String) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = 430
        stack.addArrangedSubview(label)
    }

    private func addToggle(_ title: String, _ on: Bool, _ enabled: Bool, _ action: Selector) {
        let button = NSButton(checkboxWithTitle: title, target: self, action: action)
        button.state = on ? .on : .off
        button.isEnabled = enabled
        stack.addArrangedSubview(button)
    }

    private func addButton(_ title: String, _ action: Selector) {
        stack.addArrangedSubview(NSButton(title: title, target: self, action: action))
    }

    // MARK: Actions

    @objc private func setBluetooth(_ sender: NSButton) { configure { $0.blockBluetooth = sender.state == .on } }
    @objc private func setContinuity(_ sender: NSButton) { configure { $0.blockContinuity = sender.state == .on } }
    @objc private func setVolume(_ sender: NSButton) { configure { $0.volumeLock = sender.state == .on ? .current : .off } }
    @objc private func setNotifications(_ sender: NSButton) { configure { $0.notifications = sender.state == .on } }

    private func configure(_ build: (inout ConfigurationChange) -> Void) {
        // Rebuilding afterwards puts a checkbox back if the change failed.
        commands.perform(.configure(ConfigurationChange(build))) { [weak self] in self?.reload() }
    }

    private func reload() {
        Task {
            _ = await model.refreshed()
            rebuild()
        }
    }

    @objc private func setMenuLogin(_ sender: NSButton) {
        let enabled = sender.state == .on
        saveMenuSettings { $0.menuLoginEnabled = enabled }
        do { try MenuLogin.apply(enabled) } catch { present(error.localizedDescription) }
        rebuild()
    }

    @objc private func changePauseShortcut() {
        changeShortcut(title: "Pause shortcut", reset: "Use Default", owner: .pause) { $0.pauseShortcut = $1 ?? .defaultPause }
    }
    @objc private func changeHeadsetShortcut() {
        changeShortcut(title: "Headset shortcut", reset: "Use Default", owner: .headset) { $0.headsetShortcut = $1 ?? .defaultHeadset }
    }
    @objc private func changeDeviceShortcut(_ sender: NSButton) {
        guard model.bluetooth.indices.contains(sender.tag) else { return }
        let device = model.bluetooth[sender.tag]
        let hasShortcut = MenuSettingsStore.load().shortcut(for: device) != nil
        changeShortcut(title: "Shortcut for \(device.name)", reset: hasShortcut ? "Remove Shortcut" : nil,
                       owner: .device(device)) { $0.setShortcut($1, for: device) }
    }

    private func changeShortcut(title: String, reset: String?, owner: ShortcutOwner,
                                apply: (inout MenuSettings, MenuShortcut?) -> Void) {
        let chosen: MenuShortcut?
        switch ShortcutRecorder.record(title: title, resetTitle: reset) {
        case .cancelled: return
        case .reset: chosen = nil
        case .recorded(let shortcut): chosen = shortcut
        }
        let candidate = chosen ?? (owner == .pause ? .defaultPause : owner == .headset ? .defaultHeadset : nil)
        let names = Dictionary(model.bluetooth.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        if let candidate, let user = MenuSettingsStore.load().conflict(with: candidate, owner: owner, deviceNames: names) {
            present("\(candidate.label) is already used for “\(user)”.")
            return
        }
        saveMenuSettings { apply(&$0, chosen) }
        HotkeyCenter.shared.reload()
        rebuild()
    }

    @objc private func changeConnection(_ sender: NSButton) {
        guard model.bluetooth.indices.contains(sender.tag) else { return }
        let device = model.bluetooth[sender.tag]
        sender.isEnabled = false
        commands.perform(device.connected ? .disconnect(.id(device.id)) : .connect(.id(device.id))) { [weak self] in
            self?.model.refreshBluetooth()
        }
    }

    private func saveMenuSettings(_ change: (inout MenuSettings) -> Void) {
        do { try MenuSettingsStore.update(change) } catch { present(error.localizedDescription) }
    }

    private func present(_ message: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Stereo Guard could not complete that action"
        alert.informativeText = message
        alert.beginSheetModal(for: window)
    }
}
