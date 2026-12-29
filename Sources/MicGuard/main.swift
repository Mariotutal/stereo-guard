import Foundation
import Darwin
import MicGuardCore

let help = """
Mic Guard — native macOS microphone restoration

  micguard install [--blocked-input-uid UID --preferred-input-uid UID]
                   [--stage-root PATH]
  micguard devices
  micguard configure --blocked-input-uid UID --preferred-input-uid UID
  micguard status
  micguard pause [--minutes NUMBER]
  micguard resume
  micguard once
  micguard test-input       Deliberately selects the configured headset mic
  micguard uninstall

First install: connect one Zone Vibe 100 for automatic device discovery,
or provide both UIDs from 'devices'. Device IDs are stored only locally.
Run without sudo. 'pause' persists across login/restart until resumed or expired.
"""

struct Arguments {
    let command: String
    let values: [String: String]
    init(_ args: [String]) throws {
        let aliases = ["--status": "status", "--once": "once", "--test-zone-input": "test-input"]
        command = aliases[args.first ?? "help"] ?? args.first ?? "help"
        let permitted: [String: Set<String>] = [
            "install": ["--blocked-input-uid", "--preferred-input-uid", "--stage-root"],
            "configure": ["--blocked-input-uid", "--preferred-input-uid"], "pause": ["--minutes"],
            "status": [], "devices": [], "resume": [], "once": [], "test-input": [],
            "uninstall": [], "run": [], "help": [], "--help": [],
        ]
        guard let allowed = permitted[command] else { throw GuardError("Unknown command '\(command)'. Run 'micguard help'.") }
        var parsed: [String: String] = [:]
        var index = 1
        while index < args.count {
            let key = args[index]
            guard allowed.contains(key), parsed[key] == nil, index + 1 < args.count,
                  !args[index + 1].hasPrefix("--") else { throw GuardError("Invalid or repeated option '\(key)'.") }
            parsed[key] = args[index + 1]
            index += 2
        }
        values = parsed
    }
    func configuration(at paths: InstallationPaths) throws -> Configuration {
        let blocked = values["--blocked-input-uid"]
        let preferred = values["--preferred-input-uid"]
        if let blocked, let preferred { return try Configuration(blockedInputUID: blocked, preferredInputUID: preferred) }
        guard blocked == nil && preferred == nil else { throw GuardError("Supply both input UIDs together.") }
        if FileManager.default.fileExists(atPath: paths.configuration.path) { return try Storage.configuration(at: paths) }
        guard values["--stage-root"] == nil else { throw GuardError("Staging requires explicit, nonpersonal test input UIDs.") }
        return try Configuration.discover(in: Audio.snapshot().devices)
    }
}

func announceSettingsChange() {
    DistributedNotificationCenter.default().postNotificationName(
        settingsNotification, object: String(getuid()), userInfo: nil, deliverImmediately: true)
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
        let configuration = try arguments.configuration(at: paths)
        let binary = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.resolvingSymlinksInPath()
        try Installer(paths: paths).install(binary: binary, configuration: configuration,
                                           service: stage == nil ? service : nil, stageOnly: stage != nil)
        print(stage == nil ? "Installed and running; starts at login." : "Staged only. No login service or system audio settings changed.")
        print("Installed command: \(paths.executable.path)")
    case "configure":
        guard arguments.values.count == 2 else { throw GuardError("Configure requires both --blocked-input-uid and --preferred-input-uid.") }
        let configuration = try arguments.configuration(at: paths)
        try Storage.write(configuration, to: paths.configuration)
        announceSettingsChange()
        print("Device configuration saved locally. Restoration updates within five seconds.")
    case "devices":
        let audio = try Audio.snapshot()
        for device in audio.devices where device.hasInput {
            print("\(device.name)\(device.id == audio.inputID ? " [current input]" : "")\(device.isAlive ? "" : " [unavailable]")")
            print("  UID: \(device.uid)")
        }
        print("Output: \(audio.output?.name ?? "Unavailable") (unchanged)")
    case "status":
        let configuration = try Storage.configuration(at: paths)
        let pause = try Storage.pause(at: paths)
        print("Login service: \(service.isLoaded() ? "loaded" : "not loaded")")
        print("Policy: \(pause.isPaused(at: Date()) ? "PAUSED" : "enabled")")
        if let until = pause.until, pause.isPaused(at: Date()) { print("Resumes at: \(until)") }
        print("Blocked UID: \(configuration.blockedInputUID)\nPreferred UID: \(configuration.preferredInputUID)")
        if let health = try? Storage.read(Health.self, from: paths.health) {
            let age = Date().timeIntervalSince(health.checkedAt)
            print("Helper: \(health.state) — \(health.message)\(age > 45 ? " [stale status]" : "")")
        } else { print("Helper: no health report available") }
        let audio = try Audio.snapshot()
        print("Input: \(audio.input?.name ?? "Unavailable")\nOutput: \(audio.output?.name ?? "Unavailable")")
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
        guard let input = try Audio.snapshot().devices.first(where: { $0.hasInput && $0.isAlive && $0.uid == config.blockedInputUID }) else {
            throw GuardError("Configured headset input unavailable.")
        }
        try Audio.setInput(input.id)
        print("Selected the configured headset mic for testing. Active restoration should switch it back.")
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
