import Foundation
import Darwin
import MicGuardCore

let help = """
Stereo Guard — keep Bluetooth playback in stereo

  micguard install [--preferred-input-uid UID] [--blocked-input-uid UID]
                   [--stage-root PATH]
  micguard devices
  micguard configure --preferred-input-uid UID [--blocked-input-uid UID]
  micguard status [--json]
  micguard pause [--minutes NUMBER]
  micguard resume
  micguard once
  micguard test-input       Deliberately selects a Bluetooth headset mic
  micguard uninstall

First install finds the built-in Mac microphone and blocks Bluetooth headset
inputs. Device IDs are stored only locally. Run without sudo.
"""

struct Arguments {
    let command: String
    let values: [String: String]
    let flags: Set<String>
    init(_ args: [String]) throws {
        let aliases = ["--status": "status", "--once": "once", "--test-zone-input": "test-input"]
        command = aliases[args.first ?? "help"] ?? args.first ?? "help"
        let permitted: [String: Set<String>] = [
            "install": ["--blocked-input-uid", "--preferred-input-uid", "--stage-root"],
            "configure": ["--blocked-input-uid", "--preferred-input-uid"], "pause": ["--minutes"],
            "status": ["--json"], "devices": [], "resume": [], "once": [], "test-input": [],
            "uninstall": [], "run": [], "help": [], "--help": [],
        ]
        guard let allowed = permitted[command] else { throw GuardError("Unknown command '\(command)'. Run 'micguard help'.") }
        var parsed: [String: String] = [:]
        var seenFlags: Set<String> = []
        var index = 1
        while index < args.count {
            let key = args[index]
            guard allowed.contains(key), parsed[key] == nil, !seenFlags.contains(key) else {
                throw GuardError("Invalid or repeated option '\(key)'.")
            }
            if key == "--json" {
                seenFlags.insert(key)
                index += 1
                continue
            }
            guard index + 1 < args.count, !args[index + 1].hasPrefix("--") else {
                throw GuardError("Invalid or repeated option '\(key)'.")
            }
            parsed[key] = args[index + 1]
            index += 2
        }
        values = parsed
        flags = seenFlags
    }
    func configuration(at paths: InstallationPaths) throws -> Configuration {
        let blocked = values["--blocked-input-uid"] ?? ""
        if let preferred = values["--preferred-input-uid"] {
            return try Configuration(preferredInputUID: preferred, blockedInputUID: blocked,
                                     blockBluetoothInputs: blocked.isEmpty)
        }
        guard blocked.isEmpty else { throw GuardError("Supply --preferred-input-uid with --blocked-input-uid.") }
        if FileManager.default.fileExists(atPath: paths.configuration.path) { return try Storage.configuration(at: paths) }
        guard values["--stage-root"] == nil else { throw GuardError("Staging requires an explicit preferred microphone UID.") }
        return try Configuration.discover(in: Audio.snapshot().devices)
    }
}

func announceSettingsChange() {
    DistributedNotificationCenter.default().postNotificationName(
        settingsNotification, object: String(getuid()), userInfo: nil, deliverImmediately: true)
}

func currentReport(paths: InstallationPaths, service: LaunchService) throws -> StatusReport {
    let pause = (try? Storage.pause(at: paths)) ?? PauseState()
    let audio = try Audio.snapshot()
    let quality = PlaybackQuality.assess(output: audio.output)
    let health = try? Storage.read(Health.self, from: paths.health)
    let age = health.map { Date().timeIntervalSince($0.checkedAt) } ?? 999
    return StatusReport(
        policy: pause.isPaused(at: Date()) ? "paused" : "enabled",
        input: audio.input?.name ?? "Unavailable",
        output: audio.output?.name ?? "Unavailable",
        quality: quality.rawValue,
        qualityDetail: quality.label,
        clients: Audio.inputClients(),
        health: health.map { "\($0.state) — \($0.message)\(age > 45 ? " [stale status]" : "")" } ?? "no health report available",
        helper: service.isLoaded() ? "loaded" : "not loaded"
    )
}

/// Stop the older Zone Vibe login item before Stereo Guard starts. The old
/// files stay until the new helper is installed, so a failed upgrade can
/// still be recovered by the previous product.
func migrateLegacyInstall(paths: InstallationPaths) {
    let fm = FileManager.default
    if fm.fileExists(atPath: paths.legacyAgent.path) {
        _ = try? execute("/bin/launchctl", ["bootout", "gui/\(getuid())/\(InstallationPaths.legacyLabel)"])
        try? fm.removeItem(at: paths.legacyAgent)
    }
}

func main() throws {
    let arguments = try Arguments(Array(CommandLine.arguments.dropFirst()))
    if ["help", "--help"].contains(arguments.command) { print(help); return }
    guard geteuid() != 0 else { throw GuardError("Run as your normal user, without sudo.") }
    let stage = arguments.values["--stage-root"].map { URL(fileURLWithPath: $0).standardizedFileURL }
    let paths = InstallationPaths(home: stage ?? FileManager.default.homeDirectoryForCurrentUser)
    let service = LaunchService(paths: paths)
    switch arguments.command {
    case "install":
        if stage == nil { migrateLegacyInstall(paths: paths) }
        var configuration = try arguments.configuration(at: paths)
        if stage == nil,
           !FileManager.default.fileExists(atPath: paths.configuration.path),
           let legacy = try? Storage.read(Configuration.self, from: paths.legacyDirectory.appendingPathComponent("configuration.json")),
           arguments.values["--preferred-input-uid"] == nil {
            configuration = try Configuration(preferredInputUID: legacy.preferredInputUID)
        }
        let binary = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.resolvingSymlinksInPath()
        try Installer(paths: paths).install(binary: binary, configuration: configuration,
                                           service: stage == nil ? service : nil, stageOnly: stage != nil)
        print(stage == nil ? "Installed and running; starts at login." : "Staged only. No login service or system audio settings changed.")
        print("Installed command: \(paths.executable.path)")
    case "configure":
        guard arguments.values["--preferred-input-uid"] != nil else {
            throw GuardError("Configure requires --preferred-input-uid.")
        }
        let configuration = try arguments.configuration(at: paths)
        try Storage.write(configuration, to: paths.configuration)
        announceSettingsChange()
        print("Device configuration saved locally. Restoration updates within five seconds.")
    case "devices":
        let audio = try Audio.snapshot()
        for device in audio.devices where device.hasInput {
            let kind = device.isBluetooth ? " [Bluetooth]" : ""
            print("\(device.name)\(device.id == audio.inputID ? " [current input]" : "")\(kind)\(device.isAlive ? "" : " [unavailable]")")
            print("  UID: \(device.uid)")
        }
        print("Output: \(audio.output?.name ?? "Unavailable") (unchanged)")
        print("Playback: \(PlaybackQuality.assess(output: audio.output).label)")
    case "status":
        let report = try currentReport(paths: paths, service: service)
        if arguments.flags.contains("--json") {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(report), as: UTF8.self))
            return
        }
        let configuration = try? Storage.configuration(at: paths)
        let pause = try Storage.pause(at: paths)
        print("Login service: \(report.helper)")
        print("Policy: \(pause.isPaused(at: Date()) ? "PAUSED" : "enabled")")
        if let until = pause.until, pause.isPaused(at: Date()) { print("Resumes at: \(until)") }
        if let configuration {
            print("Preferred UID: \(configuration.preferredInputUID)")
            print("Bluetooth inputs: \(configuration.blockBluetoothInputs ? "blocked" : "allowed")")
        }
        print("Helper: \(report.health)")
        print("Input: \(report.input)\nOutput: \(report.output)")
        print("Playback: \(report.qualityDetail)")
        print("Apps using a microphone: \(report.clients.isEmpty ? "none" : report.clients.joined(separator: ", "))")
    case "pause":
        _ = try Storage.configuration(at: paths)
        var until: Date?
        if let raw = arguments.values["--minutes"] {
            guard let minutes = Double(raw), minutes.isFinite, minutes > 0, minutes <= 525600 else {
                throw GuardError("Minutes must be a positive number no greater than 525600.")
            }
            until = Date().addingTimeInterval(minutes * 60)
        }
        try Storage.write(PauseState(paused: true, until: until), to: paths.pause)
        announceSettingsChange()
        print("Restoration paused\(until.map { " until \($0)" } ?? " until you run 'resume'").")
    case "resume":
        _ = try Storage.configuration(at: paths)
        try Storage.write(PauseState(), to: paths.pause)
        announceSettingsChange()
        print("Restoration enabled. The helper checks within five seconds.")
    case "once":
        let config = try Storage.configuration(at: paths)
        let pause = try Storage.pause(at: paths)
        let audio = try Audio.snapshot()
        switch Policy.decide(configuration: config, pause: pause, now: Date(), current: audio.input, devices: audio.devices) {
        case .restore(let id):
            try Audio.setInput(id)
            Thread.sleep(forTimeInterval: 0.4)
            guard try Audio.snapshot().input?.uid == config.preferredInputUID else {
                throw GuardError("Core Audio did not confirm the requested microphone change.")
            }
            print("Preferred microphone restored and verified.")
        case .preferredUnavailable: throw GuardError("Preferred microphone unavailable; input unchanged.")
        case .paused: print("Paused; input unchanged.")
        case .unchanged: print("Current input respected; no change required.")
        }
    case "test-input":
        let config = try Storage.configuration(at: paths)
        let devices = try Audio.snapshot().devices
        let headset = devices.first(where: { $0.hasInput && $0.isAlive && config.blocks($0) })
        guard let headset else { throw GuardError("No blocked headset microphone is available.") }
        try Audio.setInput(headset.id)
        print("Selected \(headset.name) for testing. Active restoration should switch it back.")
    case "uninstall":
        try Installer(paths: paths).uninstall(service: service)
        print("Uninstalled. Current audio routing was not changed.")
    case "run":
        let runtime = GuardRuntime(paths: paths)
        runtime.start()
        withExtendedLifetime(runtime) { RunLoop.main.run() }
    default: throw GuardError("Unsupported command.")
    }
}

do { try main() }
catch {
    FileHandle.standardError.write(Data("micguard: \(error)\n".utf8))
    exit(1)
}
