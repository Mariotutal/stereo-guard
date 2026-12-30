import AppKit
import StereoGuardCore
import StereoGuardSystem

/// Menu bar face of Stereo Guard. It shows StatusModel and sends Commands. It
/// does not change audio devices or settings files itself.
@MainActor
final class MenuController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model = StatusModel.shared
    private let commands = CommandCenter.shared
    private let notices = NoticeCenter()
    private let bluetoothMenu = NSMenu()
    private var settings: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item.button?.title = "…"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        notices.start()
        commands.onProblem = { [notices] in notices.showProblem($0) }
        HotkeyCenter.shared.start()
        model.onReport { [weak self] report in
            self?.item.button?.title = report.title
            self?.item.button?.setAccessibilityLabel("Stereo Guard: \(report.protectionProblem ?? report.title)")
            self?.notices.observe(report)
        }
        model.onBluetooth { [weak self] in self?.fillBluetoothMenu() }
        model.start()
        if InstallationPaths().isInstalled { applyLoginChoice() }
    }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(handle) }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let report = model.report
        defer {
            menu.addItem(.separator())
            if report.protection != .notInstalled { add(menu, "Remove Helper…", #selector(remove)) }
            add(menu, "Quit Menu", #selector(quit), key: "q")
        }
        guard model.isLoaded else { addText(menu, "Checking…"); return }
        if let problem = commands.lastProblem { addText(menu, problem); menu.addItem(.separator()) }
        switch report.protection {
        case .notInstalled:
            addText(menu, "Stereo Guard is not enabled")
            add(menu, "Enable", #selector(install))
            return
        case .needsUpdate:
            addText(menu, report.protectionProblem ?? "")
            let older = ProductVersion.isOlder(report.helperVersion.isEmpty ? nil : report.helperVersion)
            add(menu, older ? "Update Helper" : "Replace Helper with This Version", #selector(install))
            addText(menu, "Your settings are kept. Other choices return after the update.")
            menu.addItem(.separator())
            addPlayback(menu, report)
            return
        case .stopped:
            addText(menu, report.protectionProblem ?? "")
            add(menu, "Start Helper", #selector(install))
            menu.addItem(.separator())
        case .failing, .waiting:
            addText(menu, report.protectionProblem ?? "")
            menu.addItem(.separator())
        case .paused, .protecting: break
        }
        model.refreshBluetooth()
        addPlayback(menu, report)
        menu.addItem(.separator())
        addProfiles(menu, report)
        menu.addItem(.separator())
        addPause(menu, report)
        menu.addItem(.separator())
        addDevices(menu, report)
        add(menu, "Settings…", #selector(openSettings), key: ",")
        add(menu, "Open Sound Settings", #selector(openSound))
    }

    private func addPlayback(_ menu: NSMenu, _ report: StatusReport) {
        addText(menu, "Playback: \(report.playbackSummary)")
        addText(menu, "Listening through: \(report.output)")
        if !report.battery.isEmpty { addText(menu, "Headset battery: \(report.battery)") }
        addText(menu, "Microphone: \(report.input)")
        if !report.clients.isEmpty { addText(menu, "Mic in use: \(report.clients.joined(separator: ", "))") }
        if !report.callCause.isEmpty { addText(menu, report.callCause) }
        if !report.callAdvice.isEmpty { addText(menu, report.callAdvice) }
    }

    private func addProfiles(_ menu: NSMenu, _ report: StatusReport) {
        let shortcuts = MenuSettingsStore.load()
        add(menu, "Listening Profile", #selector(listening))
        add(menu, "Meeting Profile", #selector(meeting))
        add(menu, "Use Headset Microphone", #selector(useHeadset), shortcut: shortcuts.headsetShortcut)
        addSubmenu(menu, "Choose Microphone", report.inputs, empty: "No microphones") { input, entry in
            entry.action = input.available ? #selector(self.chooseMicrophone(_:)) : nil
            entry.state = input.uid == report.preferredUID ? .on : .off
        }
        let others = report.inputs.filter { $0.uid != report.preferredUID }
        addSubmenu(menu, "Fallback Microphones", others, empty: "No other microphones") { input, entry in
            entry.action = #selector(self.toggleFallback(_:))
            entry.state = report.fallbackUIDs.contains(input.uid) ? .on : .off
        }
        addSubmenu(menu, "Always Allow Microphone", others.filter { $0.bluetooth || $0.continuity || report.allowedUIDs.contains($0.uid) },
                   empty: "No headset microphones") { input, entry in
            entry.action = #selector(self.toggleAllowed(_:))
            entry.state = report.allowedUIDs.contains(input.uid) ? .on : .off
        }
        addSubmenu(menu, "Always Block Microphone", others, empty: "No other microphones") { input, entry in
            entry.action = #selector(self.toggleBlocked(_:))
            entry.state = report.blockedUIDs.contains(input.uid) ? .on : .off
        }
    }

    private func addPause(_ menu: NSMenu, _ report: StatusReport) {
        let shortcut = MenuSettingsStore.load().pauseShortcut
        if report.policy == "paused" {
            if !report.pauseUntilApp.isEmpty {
                addText(menu, "Paused until \(report.pauseUntilApp) quits")
            } else if let until = report.pausedUntil {
                addText(menu, "Paused until \(until.formatted(date: .omitted, time: .shortened))")
            }
            add(menu, "Resume Protection", #selector(resume), shortcut: shortcut)
            return
        }
        for (title, minutes) in [("Pause 15 Minutes", 15.0), ("Pause 30 Minutes", 30), ("Pause 1 Hour", 60)] {
            add(menu, title, #selector(pauseForMinutes(_:))).representedObject = minutes
        }
        add(menu, "Pause Until I Resume", #selector(pauseIndefinitely), shortcut: shortcut)
        if let app = report.pausableClient {
            add(menu, "Pause Until \(app.name) Quits", #selector(pauseUntilApp(_:))).representedObject = app.name
        }
    }

    private func addDevices(_ menu: NSMenu, _ report: StatusReport) {
        if !report.lastAudioDevice.isEmpty, !report.lastAudioDeviceConnected {
            add(menu, "Reconnect \(report.lastAudioDevice)", #selector(reconnect))
        }
        let devices = NSMenuItem(title: "Bluetooth Devices", action: nil, keyEquivalent: "")
        bluetoothMenu.supermenu?.items.first { $0.submenu === bluetoothMenu }?.submenu = nil
        devices.submenu = bluetoothMenu
        fillBluetoothMenu()
        menu.addItem(devices)
        // Checkmarks show the state, and each click sends the state the user asked for.
        add(menu, "Block Bluetooth Headset Microphones", #selector(setBluetoothBlocked(_:)), on: report.blockBluetooth)
        add(menu, "Block iPhone Continuity Microphone", #selector(setContinuityBlocked(_:)), on: report.blockContinuity)
        add(menu, "Lock Preferred Microphone Volume", #selector(setVolumeLocked(_:)), on: report.lockInputVolume)
    }

    private func fillBluetoothMenu() {
        bluetoothMenu.removeAllItems()
        for device in model.bluetooth {
            let entry = add(bluetoothMenu, "\(device.name) — \(device.connected ? "Disconnect" : "Connect")",
                            #selector(changeConnection(_:)))
            entry.representedObject = device
        }
        if bluetoothMenu.items.isEmpty { addText(bluetoothMenu, model.bluetoothProblem ?? "No paired Bluetooth devices") }
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "",
                     shortcut: MenuShortcut? = nil, on: Bool = false) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: shortcut?.menuCharacter ?? key)
        if let shortcut, shortcut.menuCharacter != nil {
            var flags: NSEvent.ModifierFlags = []
            if shortcut.control { flags.insert(.control) }
            if shortcut.option { flags.insert(.option) }
            if shortcut.command { flags.insert(.command) }
            if shortcut.shift { flags.insert(.shift) }
            entry.keyEquivalentModifierMask = flags
        }
        entry.target = self
        entry.state = on ? .on : .off
        menu.addItem(entry)
        return entry
    }

    private func addText(_ menu: NSMenu, _ text: String) {
        menu.addItem(NSMenuItem(title: text, action: nil, keyEquivalent: ""))
    }

    private func addSubmenu(_ menu: NSMenu, _ title: String, _ inputs: [StatusInput], empty: String,
                            configure: (StatusInput, NSMenuItem) -> Void) {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for input in inputs {
            let entry = NSMenuItem(title: input.name + (input.available ? "" : " (unavailable)"), action: nil, keyEquivalent: "")
            entry.representedObject = input.uid
            entry.target = self
            configure(input, entry)
            submenu.addItem(entry)
        }
        if inputs.isEmpty { addText(submenu, empty) }
        parent.submenu = submenu
        menu.addItem(parent)
    }

    // MARK: Actions

    /// Enable, update, and restart are the same safe operation.
    @objc private func install() {
        commands.perform(.install(stageRoot: nil, change: ConfigurationChange())) { [weak self] in
            if InstallationPaths().isInstalled { self?.applyLoginChoice() }
        }
    }
    @objc private func listening() { commands.perform(.listening) }
    @objc private func meeting() { commands.perform(.meeting) }
    @objc private func useHeadset() { commands.perform(.useHeadset) }
    @objc private func resume() { commands.perform(.resume) }
    @objc private func reconnect() { commands.perform(.reconnect) }
    @objc private func pauseIndefinitely() { commands.perform(.pause(minutes: nil)) }
    @objc private func pauseForMinutes(_ sender: NSMenuItem) {
        commands.perform(.pause(minutes: sender.representedObject as? Double))
    }
    @objc private func pauseUntilApp(_ sender: NSMenuItem) {
        if let app = sender.representedObject as? String { commands.perform(.pauseUntilApp(app)) }
    }
    @objc private func chooseMicrophone(_ sender: NSMenuItem) { edit(sender) { $0.preferred = $1 } }
    @objc private func toggleFallback(_ sender: NSMenuItem) {
        edit(sender) { sender.state == .on ? ($0.removeFallbacks = [$1]) : ($0.addFallbacks = [$1]) }
    }
    @objc private func toggleAllowed(_ sender: NSMenuItem) {
        edit(sender) { sender.state == .on ? ($0.removeAllowed = [$1]) : ($0.addAllowed = [$1]) }
    }
    @objc private func toggleBlocked(_ sender: NSMenuItem) {
        edit(sender) { sender.state == .on ? ($0.removeBlocked = [$1]) : ($0.addBlocked = [$1]) }
    }
    private func edit(_ sender: NSMenuItem, _ change: (inout ConfigurationChange, String) -> Void) {
        guard let uid = sender.representedObject as? String else { return }
        commands.perform(.configure(ConfigurationChange { change(&$0, uid) }))
    }
    @objc private func setBluetoothBlocked(_ sender: NSMenuItem) {
        commands.perform(.configure(ConfigurationChange { $0.blockBluetooth = sender.state == .off }))
    }
    @objc private func setContinuityBlocked(_ sender: NSMenuItem) {
        commands.perform(.configure(ConfigurationChange { $0.blockContinuity = sender.state == .off }))
    }
    @objc private func setVolumeLocked(_ sender: NSMenuItem) {
        commands.perform(.configure(ConfigurationChange { $0.volumeLock = sender.state == .off ? .current : .off }))
    }
    @objc private func changeConnection(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? StatusBluetooth else { return }
        commands.perform(device.connected ? .disconnect(.id(device.id)) : .connect(.id(device.id)))
    }
    @objc private func openSettings() {
        if settings == nil { settings = SettingsWindowController() }
        settings?.show()
    }
    @objc private func openSound() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func remove() {
        let alert = NSAlert()
        alert.messageText = "Remove Stereo Guard protection?"
        alert.informativeText = "This stops the login helper and deletes your Stereo Guard settings. Protection stays off until you enable it again."
        alert.addButton(withTitle: "Remove Helper")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { commands.perform(.uninstall) }
    }

    private func applyLoginChoice() {
        do { try MenuLogin.apply(MenuSettingsStore.load().menuLoginEnabled) }
        catch { notices.showProblem(error.localizedDescription) }
    }

    private func handle(_ url: URL) {
        guard url.scheme == "stereoguard" else { return }
        let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "name" }?.value
        switch url.host {
        case "pause": commands.perform(.pause(minutes: nil))
        case "resume": commands.perform(.resume)
        case "use-headset": commands.perform(.useHeadset)
        case "listening": commands.perform(.listening)
        case "meeting": commands.perform(.meeting)
        case "reconnect": commands.perform(.reconnect)
        case "settings": openSettings()
        case "connect": if let name { commands.perform(.connect(.name(name))) }
        case "disconnect": if let name { commands.perform(.disconnect(.name(name))) }
        default: notices.showProblem("Stereo Guard does not recognize that link.")
        }
    }
}
