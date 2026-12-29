import AppKit
import Foundation

/// The package only places this app in the user's Applications folder.
/// All configuration and service activation happen as the user who opens it.
final class SetupDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let status = NSTextField(wrappingLabelWithString: "")
    private var buttons: [NSButton] = []
    private let helper: URL
    private let installed: URL

    init(helper: URL) {
        self.helper = helper
        installed = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ZoneVibeMicGuard/micguard")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 570, height: 370),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Zone Vibe Mic Guard"
        window.center()
        let heading = NSTextField(labelWithString: "Keep your music clear")
        heading.font = .systemFont(ofSize: 25, weight: .semibold)
        let intro = NSTextField(wrappingLabelWithString:
            "Use your MacBook microphone while listening through Zone Vibe 100. Connect the headset, then enable automatic restoration.")
        intro.font = .systemFont(ofSize: 14)
        status.font = .systemFont(ofSize: 13)
        status.setContentHuggingPriority(.defaultLow, for: .vertical)
        let enable = button("Enable / Update", action: #selector(enable))
        enable.keyEquivalent = "\r"
        let row = NSStackView(views: [enable, button("Pause 30 min", action: #selector(pause)),
                                     button("Resume", action: #selector(resume)),
                                     button("Remove Helper", action: #selector(remove))])
        row.spacing = 8
        let note = NSTextField(wrappingLabelWithString:
            "The helper continues at login after this window closes. In call apps, select System Default or the MacBook microphone. Pausing lets you use the headset mic intentionally.")
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [heading, intro, status, row, note])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 19
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -28),
            intro.widthAnchor.constraint(equalTo: stack.widthAnchor),
            status.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refresh()
    }

    private func button(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded; buttons.append(button)
        return button
    }
    private func call(_ executable: URL, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = executable; process.arguments = arguments
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "MicGuardSetup", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: output])
        }
        return output
    }
    private func refresh() {
        guard FileManager.default.fileExists(atPath: installed.path) else {
            status.stringValue = "Automatic restoration is not enabled yet."
            for (index, button) in buttons.enumerated() { button.isEnabled = index == 0 }
            return
        }
        perform(executable: installed, arguments: ["status"], isStatus: true)
    }
    private func perform(executable: URL, arguments: [String], isStatus: Bool = false) {
        buttons.forEach { $0.isEnabled = false }
        if !isStatus { status.stringValue = "Applying your microphone preferences…" }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try call(executable, arguments) }
            DispatchQueue.main.async { [self] in
                buttons.forEach { $0.isEnabled = true }
                switch result {
                case .success(let output):
                    if isStatus {
                        // Show useful device state without hardware identifiers or service internals.
                        let fields = Dictionary(output.split(separator: "\n").compactMap { line -> (String, String)? in
                            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                            return parts.count == 2 ? (parts[0], parts[1]) : nil
                        }, uniquingKeysWith: { _, newest in newest })
                        let state = fields["Policy"] == "PAUSED" ? "Paused" :
                            (fields["Login service"] == "loaded" ? "Enabled" : "Stopped — click Enable / Update")
                        status.stringValue = "Automatic restoration: \(state)\nMicrophone: \(fields["Input"] ?? "Unavailable")\nListening through: \(fields["Output"] ?? "Unavailable")"
                    } else { refresh() }
                case .failure(let error):
                    status.stringValue = "Setup needs attention."
                    let alert = NSAlert()
                    alert.messageText = "Could not complete microphone setup"
                    alert.informativeText = error.localizedDescription
                    alert.alertStyle = .warning
                    alert.beginSheetModal(for: window)
                }
            }
        }
    }
    @objc private func enable() { perform(executable: helper, arguments: ["install"]) }
    @objc private func pause() { perform(executable: installed, arguments: ["pause", "--minutes", "30"]) }
    @objc private func resume() { perform(executable: installed, arguments: ["resume"]) }
    @objc private func remove() {
        let alert = NSAlert()
        alert.messageText = "Remove automatic microphone restoration?"
        alert.informativeText = "This stops the login helper and removes its settings. This setup app remains available if you want to enable it again."
        alert.addButton(withTitle: "Remove Helper"); alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [self] response in
            if response == .alertFirstButtonReturn { perform(executable: installed, arguments: ["uninstall"]) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

guard let resources = Bundle.main.resourceURL else { fatalError("Missing application resources") }
let helper = resources.appendingPathComponent("micguard")
guard FileManager.default.isExecutableFile(atPath: helper.path) else { fatalError("Missing bundled helper") }
if CommandLine.arguments.contains("--smoke-test") {
    let process = Process(); process.executableURL = helper; process.arguments = ["help"]
    do { try process.run(); process.waitUntilExit(); exit(process.terminationStatus) }
    catch { fputs("Bundled helper could not start: \(error)\n", stderr); exit(1) }
}
let application = NSApplication.shared
let delegate = SetupDelegate(helper: helper)
application.delegate = delegate
application.setActivationPolicy(.regular)
withExtendedLifetime(delegate) { application.run() }
