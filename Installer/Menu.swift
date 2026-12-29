import AppKit
import Foundation

/// Menu bar face of Stereo Guard. It only reads status and asks the helper
/// to pause, resume, or uninstall. It does not change audio devices itself.
final class MenuDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let pathsHome = FileManager.default.homeDirectoryForCurrentUser
    private var timer: Timer?
    private var report: [String: Any] = [:]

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
        menu.addItem(withTitle: "Microphone: \(input)", action: nil, keyEquivalent: "")
        if !clients.isEmpty {
            menu.addItem(withTitle: "Mic in use: \(clients.joined(separator: ", "))", action: nil, keyEquivalent: "")
        }
        if quality == "Call mode" {
            menu.addItem(withTitle: "An app may be using the headset mic", action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        if policy == "paused" {
            menu.addItem(withTitle: "Resume protection", action: #selector(resume), keyEquivalent: "")
        } else {
            menu.addItem(withTitle: "Pause 30 minutes", action: #selector(pauseHalfHour), keyEquivalent: "")
            menu.addItem(withTitle: "Pause until I resume", action: #selector(pauseForever), keyEquivalent: "")
        }
        menu.addItem(withTitle: "Open Sound Settings", action: #selector(openSound), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Remove Helper", action: #selector(remove), keyEquivalent: "")
        menu.addItem(withTitle: "Quit Menu", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        menu.items.first?.isEnabled = false
    }

    private func refresh() {
        guard FileManager.default.fileExists(atPath: helper.path) else {
            item.button?.title = "Mic"
            report = [:]
            return
        }
        if let data = try? call(helper, ["status", "--json"]),
           let object = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any] {
            report = object
        }
        let policy = report["policy"] as? String
        let quality = report["quality"] as? String
        if policy == "paused" { item.button?.title = "Paused" }
        else if quality == "callMode" { item.button?.title = "Call" }
        else if quality == "stereo" { item.button?.title = "Stereo" }
        else { item.button?.title = "Mic" }
    }

    @discardableResult
    private func call(_ executable: URL, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "StereoGuard", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: output])
        }
        return output
    }

    @objc private func enable() {
        do {
            try call(bundledHelper, ["install"])
            refresh()
        } catch { present(error) }
    }
    @objc private func pauseHalfHour() { runInstalled(["pause", "--minutes", "30"]) }
    @objc private func pauseForever() { runInstalled(["pause"]) }
    @objc private func resume() { runInstalled(["resume"]) }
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
