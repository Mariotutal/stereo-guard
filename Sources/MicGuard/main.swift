import Foundation
import Darwin
import MicGuardCore

let help = """
Stereo Guard — keep Bluetooth playback in stereo

  micguard install [--preferred-input-uid UID] [--blocked-input-uid UID]
                   [--stage-root PATH]
  micguard devices
  micguard configure --preferred-input-uid UID
                     [--fallback-input-uid UID] [--allow-input-uid UID]
                     [--blocked-input-uid UID]
                     [--block-bluetooth | --allow-bluetooth]
                     [--block-continuity | --allow-continuity]
                     [--lock-input-volume current|NUMBER | --unlock-input-volume]
  micguard status [--json]
  micguard pause [--minutes NUMBER]
  micguard resume
  micguard use-headset
  micguard once
  micguard test-input       Deliberately selects a Bluetooth headset mic
  micguard uninstall

First install finds the built-in Mac microphone and blocks Bluetooth headset
inputs. Device IDs are stored only locally. Run without sudo.
"""

struct Arguments {
    let command: String
    let values: [String: String]
    let lists: [String: [String]]
    let flags: Set<String>
    init(_ args: [String]) throws {
        let aliases = ["--status": "status", "--once": "once", "--test-zone-input": "test-input"]
        command = aliases[args.first ?? "help"] ?? args.first ?? "help"
        let valueOptions: [String: Set<String>] = [
            "install": ["--blocked-input-uid", "--preferred-input-uid", "--stage-root"],
            "configure": ["--blocked-input-uid", "--preferred-input-uid", "--lock-input-volume"],
            "pause": ["--minutes"],
        ]
        let listOptions: [String: Set<String>] = [
            "configure": ["--fallback-input-uid", "--allow-input-uid"],
        ]
        let flagOptions: [String: Set<String>] = [
            "status": ["--json"],
            "configure": ["--block-bluetooth", "--allow-bluetooth", "--block-continuity",
                          "--allow-continuity", "--unlock-input-volume"],
        ]
        let known = Set(valueOptions.keys).union(listOptions.keys).union(flagOptions.keys)
            .union(["devices", "resume", "once", "test-input", "uninstall", "run", "help", "--help", "use-headset"])
        guard known.contains(command) else { throw GuardError("Unknown command '\(command)'. Run 'micguard help'.") }
        var parsed: [String: String] = [:]
        var parsedLists: [String: [String]] = [:]
        var seenFlags: Set<String> = []
        var index = 1
        while index < args.count {
            let key = args[index]
            if flagOptions[command]?.contains(key) == true {
                guard !seenFlags.contains(key) else { throw GuardError("Invalid or repeated option '\(key)'.") }
                seenFlags.insert(key)
                index += 1
                continue
            }
            guard index + 1 < args.count, !args[index + 1].hasPrefix("--") else {
                throw GuardError("Invalid or repeated option '\(key)'.")
            }
            if listOptions[command]?.contains(key) == true {
                parsedLists[key, default: []].append(args[index + 1])
                index += 2
                continue
            }
            guard valueOptions[command]?.contains(key) == true, parsed[key] == nil else {
                throw GuardError("Invalid or repeated option '\(key)'.")
            }
            parsed[key] = args[index + 1]
            index += 2
        }
        values = parsed
        lists = parsedLists
        flags = seenFlags
    }

    func configuration(at paths: InstallationPaths, devices: [InputDevice]) throws -> Configuration {
        var configuration: Configuration
        if FileManager.default.fileExists(atPath: paths.configuration.path) {
            configuration = try Storage.configuration(at: paths)
        } else if let preferred = values["--preferred-input-uid"] {
            configuration = try Configuration(preferredInputUID: preferred)
        } else if values["--stage-root"] != nil {
            throw GuardError("Staging requires an explicit preferred microphone UID.")
        } else {
            configuration = try Configuration.discover(in: devices)
        }
        if let preferred = values["--preferred-input-uid"] { configuration.preferredInputUID = preferred }
        if let blocked = values["--blocked-input-uid"] { configuration.blockedInputUID = blocked }
        if let fallbacks = lists["--fallback-input-uid"] {
            configuration.fallbackInputUIDs = fallbacks.filter { !$0.isEmpty }
        }
        if let allowed = lists["--allow-input-uid"] {
            configuration.allowedInputUIDs = allowed.filter { !$0.isEmpty }
        }
        if flags.contains("--block-bluetooth") { configuration.blockBluetoothInputs = true }
        if flags.contains("--allow-bluetooth") { configuration.blockBluetoothInputs = false }
        if flags.contains("--block-continuity") { configuration.blockContinuityInputs = true }
        if flags.contains("--allow-continuity") { configuration.blockContinuityInputs = false }
        if flags.contains("--unlock-input-volume") {
            configuration.lockInputVolume = false
            configuration.lockedInputVolume = nil
        }
        if let raw = values["--lock-input-volume"] {
            let volume: Float
            if raw == "current" {
                guard let current = devices.first(where: { $0.uid == configuration.preferredInputUID })?.inputVolume else {
                    throw GuardError("The preferred microphone does not expose a volume control.")
                }
                volume = current
            } else if let parsed = Float(raw), parsed >= 0, parsed <= 1 {
                volume = parsed
            } else {
                throw GuardError("Locked input volume must be 'current' or a number between 0 and 1.")
            }
            configuration.lockInputVolume = true
            configuration.lockedInputVolume = volume
        }
        try configuration.validate()
        return configuration
    }
}

func announceSettingsChange() {
    DistributedNotificationCenter.default().postNotificationName(
        settingsNotification, object: String(getuid()), userInfo: nil, deliverImmediately: true)
}

func currentReport(paths: InstallationPaths, service: LaunchService) throws -> StatusReport {
    let pause = (try? Storage.pause(at: paths)) ?? PauseState()
    let configuration = try? Storage.configuration(at: paths)
    let audio = try Audio.snapshot()
    let quality = PlaybackQuality.assess(output: audio.output)
    let health = try? Storage.read(Health.self, from: paths.health)
    let age = health.map { Date().timeIntervalSince($0.checkedAt) } ?? 999
    let batteries = AccessoryBatteryReader.levels()
    let battery = audio.output.flatMap { AccessoryBattery.level(for: $0.name, in: batteries) }
        .map { "\($0)%" } ?? ""
    let inputs = audio.devices.filter(\.hasInput).map { device in
        StatusInput(name: device.name, uid: device.uid, bluetooth: device.isBluetooth,
                    continuity: device.isContinuity, current: device.id == audio.inputID,
                    allowed: configuration?.allowedInputUIDs.contains(device.uid) ?? false)
    }
    return StatusReport(
        policy: pause.isPaused(at: Date()) ? "paused" : "enabled",
        input: audio.input?.name ?? "Unavailable",
        output: audio.output?.name ?? "Unavailable",
        quality: quality.rawValue,
        qualityDetail: quality.label,
        clients: Audio.inputClients(),
        health: health.map { "\($0.state) — \($0.message)\(age > 45 ? " [stale status]" : "")" } ?? "no health report available",
        helper: service.isLoaded() ? "loaded" : "not loaded",
        preferredUID: configuration?.preferredInputUID ?? "",
        fallbackUIDs: configuration?.fallbackInputUIDs ?? [],
        allowedUIDs: configuration?.allowedInputUIDs ?? [],
        blockBluetooth: configuration?.blockBluetoothInputs ?? true,
        blockContinuity: configuration?.blockContinuityInputs ?? false,
        lockInputVolume: configuration?.lockInputVolume ?? false,
        battery: battery,
        inputs: inputs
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
        let devices = (try? Audio.snapshot().devices) ?? []
        var configuration = try arguments.configuration(at: paths, devices: devices)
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
        let configuration = try arguments.configuration(at: paths, devices: (try? Audio.snapshot().devices) ?? [])
        try Storage.write(configuration, to: paths.configuration)
        announceSettingsChange()
        print("Device configuration saved locally. Restoration updates within five seconds.")
    case "devices":
        let audio = try Audio.snapshot()
        for device in audio.devices where device.hasInput {
            var kind = ""
            if device.isBluetooth { kind += " [Bluetooth]" }
            if device.isContinuity { kind += " [Continuity]" }
            print("\(device.name)\(device.id == audio.inputID ? " [current input]" : "")\(kind)\(device.isAlive ? "" : " [unavailable]")")
            print("  UID: \(device.uid)")
        }
        print("Output: \(audio.output?.name ?? "Unavailable") (unchanged)")
        print("Playback: \(PlaybackQuality.assess(output: audio.output).label)")
        if let output = audio.output, let level = AccessoryBattery.level(for: output.name, in: AccessoryBatteryReader.levels()) {
            print("Battery: \(level)%")
        }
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
            if !configuration.fallbackInputUIDs.isEmpty {
                print("Fallback UIDs: \(configuration.fallbackInputUIDs.joined(separator: ", "))")
            }
            if !configuration.allowedInputUIDs.isEmpty {
                print("Allowed UIDs: \(configuration.allowedInputUIDs.joined(separator: ", "))")
            }
            print("Bluetooth inputs: \(configuration.blockBluetoothInputs ? "blocked" : "allowed")")
            print("Continuity inputs: \(configuration.blockContinuityInputs ? "blocked" : "allowed")")
            print("Input volume lock: \(configuration.lockInputVolume ? "on" : "off")")
        }
        print("Helper: \(report.health)")
        print("Input: \(report.input)\nOutput: \(report.output)")
        print("Playback: \(report.qualityDetail)")
        if !report.battery.isEmpty { print("Battery: \(report.battery)") }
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
    case "use-headset":
        let config = try Storage.configuration(at: paths)
        let devices = try Audio.snapshot().devices
        guard let headset = devices.first(where: { $0.hasInput && $0.isAlive && ($0.isBluetooth || config.blocks($0)) }) else {
            throw GuardError("No headset microphone is available.")
        }
        try Storage.write(PauseState(paused: true), to: paths.pause)
        try Audio.setInput(headset.id)
        announceSettingsChange()
        print("Paused protection and selected \(headset.name). Resume when you want stereo playback again.")
    case "once":
        let config = try Storage.configuration(at: paths)
        let pause = try Storage.pause(at: paths)
        let audio = try Audio.snapshot()
        switch Policy.decide(configuration: config, pause: pause, now: Date(), current: audio.input, devices: audio.devices) {
        case .restore(let id):
            try Audio.setInput(id)
            Thread.sleep(forTimeInterval: 0.4)
            guard try Audio.snapshot().input?.id == id else {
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
