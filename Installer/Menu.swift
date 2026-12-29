import AppKit
import Foundation

/// Menu bar face of Stereo Guard. It only reads status and asks the helper
/// to change settings. It does not change audio devices itself.
final class MenuDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let pathsHome = FileManager.default.homeDirectoryForCurrentUser
    private var timer: Timer?
    private var report: [String: Any] = [:]
    private var refreshing = false
    private var statusProblem = ""

    private var helper: URL {
        pathsHome.appendingPathComponent("Library/Application Support/StereoGuard/micguard")
    }
    private var bundledHelper: URL {
        Bundle.main.resourceURL!.appendingPathComponent("micguard")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item.button?.title = "Stereo"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        if CommandLine.arguments.contains("--enable") { enable() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let installed = FileManager.default.fileExists(atPath: helper.path)
        if !installed {
            menu.addItem(withTitle: "Stereo Guard is not enabled", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Enable", action: #selector(enable), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Stereo Guard", action: #selector(quit), keyEquivalent: "q")
            menu.items.forEach { $0.target = self }
            return
        }
        let quality = report["qualityDetail"] as? String ?? "Unknown"
        let input = report["input"] as? String ?? "Unavailable"
        let output = report["output"] as? String ?? "Unavailable"
        let policy = report["policy"] as? String ?? "unknown"
        let clients = report["clients"] as? [String] ?? []
        menu.addItem(withTitle: "Playback: \(quality)", action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "Listening through: \(output)", action: nil, keyEquivalent: "")
        if let battery = report["battery"] as? String, !battery.isEmpty {
            menu.addItem(withTitle: "Headset battery: \(battery)", action: nil, keyEquivalent: "")
        }
        menu.addItem(withTitle: "Microphone: \(input)", action: nil, keyEquivalent: "")
        if !clients.isEmpty {
            menu.addItem(withTitle: "Mic in use: \(clients.joined(separator: ", "))", action: nil, keyEquivalent: "")
        }
        if quality == "Call mode" {
            menu.addItem(withTitle: "An app may be using the headset mic", action: nil, keyEquivalent: "")
        }
        let helperState = report["helper"] as? String ?? ""
        let health = report["health"] as? String ?? ""
        if !statusProblem.isEmpty {
            menu.addItem(withTitle: statusProblem, action: nil, keyEquivalent: "")
        } else if helperState != "loaded" {
            menu.addItem(withTitle: "Helper is not running", action: nil, keyEquivalent: "")
        } else if health.contains("error") || health.contains("stale") || health.contains("waiting") {
            menu.addItem(withTitle: health, action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(microphoneMenu())
        menu.addItem(fallbackMenu())
        menu.addItem(withTitle: "Use Headset Microphone", action: #selector(useHeadset), keyEquivalent: "")
        menu.addItem(allowMenu())
        menu.addItem(.separator())
        if policy == "paused" {
            menu.addItem(withTitle: "Resume protection", action: #selector(resume), keyEquivalent: "")
        } else {
            menu.addItem(withTitle: "Pause 15 minutes", action: #selector(pauseQuarterHour), keyEquivalent: "")
            menu.addItem(withTitle: "Pause 30 minutes", action: #selector(pauseHalfHour), keyEquivalent: "")
            menu.addItem(withTitle: "Pause 1 hour", action: #selector(pauseHour), keyEquivalent: "")
            menu.addItem(withTitle: "Pause until I resume", action: #selector(pauseForever), keyEquivalent: "")
        }
        let bluetoothBlocked = report["blockBluetooth"] as? Bool ?? true
        menu.addItem(withTitle: bluetoothBlocked ? "Allow Bluetooth Headset Microphones" : "Block Bluetooth Headset Microphones",
                     action: #selector(toggleBluetooth), keyEquivalent: "")
        let continuityOn = report["blockContinuity"] as? Bool ?? false
        menu.addItem(withTitle: continuityOn ? "Allow iPhone Continuity Microphone" : "Block iPhone Continuity Microphone",
                     action: #selector(toggleContinuity), keyEquivalent: "")
        let volumeLocked = report["lockInputVolume"] as? Bool ?? false
        menu.addItem(withTitle: volumeLocked ? "Unlock Microphone Volume" : "Lock Current Microphone Volume",
                     action: #selector(toggleVolumeLock), keyEquivalent: "")
        menu.addItem(withTitle: "Open Sound Settings", action: #selector(openSound), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Remove Helper", action: #selector(remove), keyEquivalent: "")
        menu.addItem(withTitle: "Quit Menu", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        menu.items.first?.isEnabled = false
    }

    private func inputs() -> [[String: Any]] {
        report["inputs"] as? [[String: Any]] ?? []
    }

    private func microphoneMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Choose Microphone", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let preferred = report["preferredUID"] as? String ?? ""
        for input in inputs() {
            let name = input["name"] as? String ?? "Microphone"
            let uid = input["uid"] as? String ?? ""
            let entry = NSMenuItem(title: name, action: #selector(chooseMicrophone(_:)), keyEquivalent: "")
            entry.representedObject = uid
            entry.state = uid == preferred ? .on : .off
            entry.target = self
            submenu.addItem(entry)
        }
        item.submenu = submenu
        return item
    }

    private func fallbackMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Fallback Microphones", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let preferred = report["preferredUID"] as? String ?? ""
        let fallbacks = Set(report["fallbackUIDs"] as? [String] ?? [])
        for input in inputs() {
            let uid = input["uid"] as? String ?? ""
            guard uid != preferred else { continue }
            let name = input["name"] as? String ?? "Microphone"
            let entry = NSMenuItem(title: name, action: #selector(toggleFallback(_:)), keyEquivalent: "")
            entry.representedObject = uid
            entry.state = fallbacks.contains(uid) ? .on : .off
            entry.target = self
            submenu.addItem(entry)
        }
        if submenu.items.isEmpty {
            submenu.addItem(withTitle: "No other microphones available", action: nil, keyEquivalent: "")
        }
        item.submenu = submenu
        return item
    }

    private func allowMenu() -> NSMenuItem {
        let item = NSMenuItem(title: "Always Allow Microphone", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let allowed = Set(report["allowedUIDs"] as? [String] ?? [])
        for input in inputs() where (input["bluetooth"] as? Bool ?? false) || (input["continuity"] as? Bool ?? false) {
            let name = input["name"] as? String ?? "Microphone"
            let uid = input["uid"] as? String ?? ""
            let entry = NSMenuItem(title: name, action: #selector(toggleAllowed(_:)), keyEquivalent: "")
            entry.representedObject = uid
            entry.state = allowed.contains(uid) ? .on : .off
            entry.target = self
            submenu.addItem(entry)
        }
        if submenu.items.isEmpty {
            submenu.addItem(withTitle: "No headset microphones available", action: nil, keyEquivalent: "")
        }
        item.submenu = submenu
        return item
    }

    private func refresh() {
        guard FileManager.default.fileExists(atPath: helper.path) else {
            item.button?.title = "Mic"
            report = [:]
            statusProblem = ""
            return
        }
        guard !refreshing else { return }
        refreshing = true
        let helper = self.helper
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result: Result<[String: Any], Error>
            do {
                let data = try self?.call(helper, ["status", "--json"]) ?? ""
                guard let object = try JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any] else {
                    throw NSError(domain: "StereoGuard", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Helper status was not valid JSON."])
                }
                result = .success(object)
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshing = false
                switch result {
                case .success(let object):
                    self.report = object
                    self.statusProblem = ""
                case .failure:
                    self.statusProblem = "Helper status is unavailable"
                }
                let policy = self.report["policy"] as? String
                let quality = self.report["quality"] as? String
                if !self.statusProblem.isEmpty { self.item.button?.title = "Mic" }
                else if policy == "paused" { self.item.button?.title = "Paused" }
                else if quality == "callMode" { self.item.button?.title = "Call" }
                else if quality == "stereo" { self.item.button?.title = "Stereo" }
                else { self.item.button?.title = "Mic" }
            }
        }
    }

    @discardableResult
    private func call(_ executable: URL, _ arguments: [String], timeout: TimeInterval = 6) throws -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        try process.run()
        let outputBox = MenuOutputBox()
        let errorBox = MenuOutputBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outputBox.data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errorBox.data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            group.wait()
            throw NSError(domain: "StereoGuard", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "The helper did not finish in time."])
        }
        group.wait()
        let output = String(decoding: outputBox.data, as: UTF8.self)
        let errorOutput = String(decoding: errorBox.data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "StereoGuard", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: errorOutput.isEmpty ? output : errorOutput])
        }
        return output
    }

    @objc private func enable() {
        do {
            try call(bundledHelper, ["install"])
            refresh()
        } catch { present(error) }
    }
    @objc private func pauseQuarterHour() { runInstalled(["pause", "--minutes", "15"]) }
    @objc private func pauseHalfHour() { runInstalled(["pause", "--minutes", "30"]) }
    @objc private func pauseHour() { runInstalled(["pause", "--minutes", "60"]) }
    @objc private func pauseForever() { runInstalled(["pause"]) }
    @objc private func resume() { runInstalled(["resume"]) }
    @objc private func useHeadset() { runInstalled(["use-headset"]) }
    @objc private func toggleBluetooth() {
        let blocked = report["blockBluetooth"] as? Bool ?? true
        runInstalled(["configure", blocked ? "--allow-bluetooth" : "--block-bluetooth"])
    }
    @objc private func toggleContinuity() {
        let blocked = report["blockContinuity"] as? Bool ?? false
        runInstalled(["configure", blocked ? "--allow-continuity" : "--block-continuity"])
    }
    @objc private func toggleVolumeLock() {
        let locked = report["lockInputVolume"] as? Bool ?? false
        if locked {
            runInstalled(["configure", "--unlock-input-volume"])
            return
        }
        runInstalled(["configure", "--lock-input-volume", "current"])
    }
    @objc private func chooseMicrophone(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String else { return }
        runInstalled(["configure", "--preferred-input-uid", uid])
    }
    @objc private func toggleFallback(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String else { return }
        var fallbacks = report["fallbackUIDs"] as? [String] ?? []
        if let index = fallbacks.firstIndex(of: uid) { fallbacks.remove(at: index) }
        else { fallbacks.append(uid) }
        var arguments = ["configure"]
        if fallbacks.isEmpty {
            // An empty repeated flag cannot clear the list, so write a sentinel the helper treats as none.
            arguments += ["--fallback-input-uid", ""]
        } else {
            for fallback in fallbacks { arguments += ["--fallback-input-uid", fallback] }
        }
        runInstalled(arguments)
    }
    @objc private func toggleAllowed(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String else { return }
        var allowed = report["allowedUIDs"] as? [String] ?? []
        if let index = allowed.firstIndex(of: uid) { allowed.remove(at: index) }
        else { allowed.append(uid) }
        var arguments = ["configure"]
        if allowed.isEmpty { arguments += ["--allow-input-uid", ""] }
        else { for uid in allowed { arguments += ["--allow-input-uid", uid] } }
        runInstalled(arguments)
    }
    @objc private func openSound() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!)
    }
    @objc private func remove() {
        let alert = NSAlert()
        alert.messageText = "Remove Stereo Guard protection?"
        alert.informativeText = "This stops the login helper. Bluetooth playback protection will stop until you enable it again."
        alert.addButton(withTitle: "Remove Helper")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { runInstalled(["uninstall"]) }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    private func runInstalled(_ arguments: [String]) {
        do { try call(helper, arguments); refresh() }
        catch { present(error) }
    }
    private func present(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Stereo Guard could not complete that action"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}

private final class MenuOutputBox {
    var data = Data()
}

if CommandLine.arguments.contains("--smoke-test") {
    let helper = Bundle.main.resourceURL!.appendingPathComponent("micguard")
    let process = Process(); process.executableURL = helper; process.arguments = ["help"]
    do { try process.run(); process.waitUntilExit(); exit(process.terminationStatus) }
    catch { fputs("Bundled helper could not start: \(error)\n", stderr); exit(1) }
}

let application = NSApplication.shared
let delegate = MenuDelegate()
application.delegate = delegate
withExtendedLifetime(delegate) { application.run() }
