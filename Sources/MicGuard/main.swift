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
                     [--notifications | --no-notifications]
  micguard status [--json]
  micguard pause [--minutes NUMBER] [--until-app NAME]
  micguard resume
  micguard listening
  micguard meeting
  micguard use-headset
  micguard bluetooth
  micguard connect --name NAME
  micguard disconnect --name NAME
  micguard reconnect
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
            "pause": ["--minutes", "--until-app"],
            "connect": ["--name"],
            "disconnect": ["--name"],
        ]
        let listOptions: [String: Set<String>] = [
            "configure": ["--fallback-input-uid", "--allow-input-uid"],
        ]
        let flagOptions: [String: Set<String>] = [
            "status": ["--json"],
            "configure": ["--block-bluetooth", "--allow-bluetooth", "--block-continuity",
                          "--allow-continuity", "--unlock-input-volume",
                          "--notifications", "--no-notifications"],
        ]
        let known = Set(valueOptions.keys).union(listOptions.keys).union(flagOptions.keys)
            .union(["devices", "resume", "once", "test-input", "uninstall", "run", "help", "--help",
                    "use-headset", "bluetooth", "listening", "meeting", "reconnect"])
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
        if flags.contains("--block-bluetooth") && flags.contains("--allow-bluetooth") {
            throw GuardError("Choose either --block-bluetooth or --allow-bluetooth.")
        }
        if flags.contains("--block-continuity") && flags.contains("--allow-continuity") {
            throw GuardError("Choose either --block-continuity or --allow-continuity.")
        }
        if let preferred = values["--preferred-input-uid"] { configuration.choosePreferred(preferred) }
        if let blocked = values["--blocked-input-uid"] { configuration.blockedInputUID = blocked }
        if let fallbacks = lists["--fallback-input-uid"] {
            configuration.fallbackInputUIDs = fallbacks.filter { !$0.isEmpty && $0 != configuration.preferredInputUID }
        }
        if let allowed = lists["--allow-input-uid"] {
            configuration.allowedInputUIDs = allowed.filter { !$0.isEmpty && $0 != configuration.preferredInputUID }
        }
        if flags.contains("--block-bluetooth") { configuration.blockBluetoothInputs = true }
        if flags.contains("--allow-bluetooth") { configuration.blockBluetoothInputs = false }
        if flags.contains("--block-continuity") { configuration.blockContinuityInputs = true }
        if flags.contains("--allow-continuity") { configuration.blockContinuityInputs = false }
        if flags.contains("--notifications") { configuration.notificationsEnabled = true }
        if flags.contains("--no-notifications") { configuration.notificationsEnabled = false }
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

func resolvedPause(at paths: InstallationPaths) -> PauseState {
    var pause = (try? Storage.pause(at: paths)) ?? PauseState()
    if pause.paused, let app = pause.untilApp, !AppPresence.isRunning(named: app) {
        pause = PauseState()
        try? Storage.write(pause, to: paths.pause)
    }
    return pause
}

func currentReport(paths: InstallationPaths, service: LaunchService) throws -> StatusReport {
    let pause = resolvedPause(at: paths)
    let configuration = try? Storage.configuration(at: paths)
    let audio = try Audio.snapshot()
    let quality = PlaybackQuality.assess(output: audio.output)
    let health = try? Storage.read(Health.self, from: paths.health)
    let age = health.map { Date().timeIntervalSince($0.checkedAt) } ?? 999
    let batteries = AccessoryBatteryReader.levels()
    let batteryLevel = audio.output.flatMap { AccessoryBattery.level(for: $0.name, in: batteries) }
    let battery = batteryLevel.map { "\($0)%" } ?? ""
    let clients = Audio.inputClients()
    let preferredName = audio.devices.first(where: { $0.uid == configuration?.preferredInputUID })?.name
        ?? "the preferred microphone"
    let diagnosis = CallDiagnosis.explain(quality: quality, inputName: audio.input?.name ?? "",
                                          preferredName: preferredName, clients: clients,
                                          inputIsPreferred: audio.input?.uid == configuration?.preferredInputUID)
    let bluetooth = BluetoothRadio.statusDevices()
    var lastAudio = (try? Storage.read(LastAudioDevice.self, from: paths.lastAudioDevice))?.name ?? ""
    if let connected = bluetooth.first(where: { $0.audio && $0.connected }) {
        lastAudio = connected.name
        if FileManager.default.fileExists(atPath: paths.directory.path) {
            try? Storage.write(LastAudioDevice(name: lastAudio), to: paths.lastAudioDevice)
        }
    } else if lastAudio.isEmpty, let output = audio.output, output.isBluetooth {
        lastAudio = output.name
    }
    let liveInputs = audio.devices.filter(\.hasInput).map { device in
        StatusInput(name: device.name, uid: device.uid, bluetooth: device.isBluetooth,
                    continuity: device.isContinuity, current: device.id == audio.inputID,
                    allowed: configuration?.allowedInputUIDs.contains(device.uid) ?? false)
    }
    let remembered = (try? Storage.read([KnownDevice].self, from: paths.knownDevices)) ?? []
    let liveKnown = liveInputs.map { KnownDevice(name: $0.name, uid: $0.uid, bluetooth: $0.bluetooth, continuity: $0.continuity) }
    let updatedKnown = DeviceMemory.remember(live: liveKnown, previous: remembered)
    if FileManager.default.fileExists(atPath: paths.directory.path), updatedKnown != remembered {
        try? Storage.write(updatedKnown, to: paths.knownDevices)
    }
    let inputs = DeviceMemory.merge(live: liveInputs, remembered: updatedKnown,
                                    preferredUID: configuration?.preferredInputUID ?? "",
                                    fallbackUIDs: configuration?.fallbackInputUIDs ?? [],
                                    allowedUIDs: configuration?.allowedInputUIDs ?? [])
    return StatusReport(
        policy: pause.isPaused(at: Date(), untilAppRunning: pause.untilApp.map { AppPresence.isRunning(named: $0) } ?? true) ? "paused" : "enabled",
        input: audio.input?.name ?? "Unavailable",
        output: audio.output?.name ?? "Unavailable",
        quality: quality.rawValue,
        qualityDetail: quality.label,
        clients: clients,
        health: health.map { "\($0.state) — \($0.message)\(age > 45 ? " [stale status]" : "")" } ?? "no health report available",
        helper: service.isLoaded() ? "loaded" : "not loaded",
        preferredUID: configuration?.preferredInputUID ?? "",
        fallbackUIDs: configuration?.fallbackInputUIDs ?? [],
        allowedUIDs: configuration?.allowedInputUIDs ?? [],
        blockBluetooth: configuration?.blockBluetoothInputs ?? true,
        blockContinuity: configuration?.blockContinuityInputs ?? false,
        lockInputVolume: configuration?.lockInputVolume ?? false,
        battery: battery,
        notifications: configuration?.notificationsEnabled ?? true,
        inputs: inputs,
        bluetoothDevices: bluetooth,
        outputFormat: OutputFormat.label(sampleRate: audio.output?.sampleRate ?? 0,
                                         channels: audio.output?.outputChannels ?? 0),
        callCause: diagnosis.cause,
        callAdvice: diagnosis.advice,
        lingeringCall: diagnosis.lingering,
        pauseUntilApp: pause.untilApp ?? "",
        lastAudioDevice: lastAudio,
        batteryPercent: batteryLevel ?? -1
    )
}

/// Stop the older Zone Vibe login item only after Stereo Guard is ready.
/// If the new install fails, the previous helper stays in place.
func retireLegacyInstall(paths: InstallationPaths) throws {
    try launchctlBootout(InstallationPaths.legacyLabel)
    let fm = FileManager.default
    if fm.fileExists(atPath: paths.legacyAgent.path) {
        try fm.removeItem(at: paths.legacyAgent)
    }
}

func startMenuAgentIfNeeded(paths: InstallationPaths) {
    guard FileManager.default.fileExists(atPath: paths.menuAgent.path) else { return }
    do {
        try launchctlBootout(InstallationPaths.menuLabel)
        try launchctlBootstrap(paths.menuAgent)
    } catch {
        FileHandle.standardError.write(Data("micguard: menu login item was written but could not be started: \(error)\n".utf8))
    }
}

func useHeadset(paths: InstallationPaths) throws {
    let config = try Storage.configuration(at: paths)
    let audio = try Audio.snapshot()
    guard let headset = headsetMicrophone(in: audio.devices, output: audio.output, configuration: config) else {
        throw GuardError("No headset microphone is available.")
    }
    let previousPause = try Storage.pause(at: paths)
    try Storage.write(PauseState(paused: true), to: paths.pause)
    do { try Audio.setInput(headset.id) }
    catch {
        try? Storage.write(previousPause, to: paths.pause)
        throw error
    }
    announceSettingsChange()
    print("Paused protection and selected \(headset.name). Resume when you want stereo playback again.")
}

func headsetMicrophone(in devices: [InputDevice], output: InputDevice?, configuration: Configuration) -> InputDevice? {
    let candidates = devices.filter { $0.hasInput && $0.isAlive && ($0.isBluetooth || configuration.blocks($0) || $0.isContinuity) }
    if let output {
        if let match = candidates.first(where: { $0.name == output.name }) { return match }
        if let match = candidates.first(where: {
            $0.name.localizedCaseInsensitiveContains(output.name) || output.name.localizedCaseInsensitiveContains($0.name)
        }) { return match }
    }
    return candidates.first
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
        if stage == nil {
            try retireLegacyInstall(paths: paths)
            startMenuAgentIfNeeded(paths: paths)
        }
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
        let pause = resolvedPause(at: paths)
        print("Login service: \(report.helper)")
        print("Policy: \(report.policy == "paused" ? "PAUSED" : "enabled")")
        if let until = pause.until, report.policy == "paused" { print("Resumes at: \(until)") }
        if !report.pauseUntilApp.isEmpty, report.policy == "paused" {
            print("Resumes when \(report.pauseUntilApp) quits")
        }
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
            print("Notifications: \(configuration.notificationsEnabled ? "on" : "off")")
        }
        print("Helper: \(report.health)")
        print("Input: \(report.input)\nOutput: \(report.output)")
        print("Playback: \(report.qualityDetail)")
        if !report.outputFormat.isEmpty { print("Output format: \(report.outputFormat)") }
        if !report.battery.isEmpty { print("Battery: \(report.battery)") }
        print("Apps using a microphone: \(report.clients.isEmpty ? "none" : report.clients.joined(separator: ", "))")
        if !report.callCause.isEmpty { print("Call mode: \(report.callCause)") }
        if !report.callAdvice.isEmpty { print("What to do: \(report.callAdvice)") }
        for device in report.bluetoothDevices where device.audio {
            print("Bluetooth: \(device.name) (\(device.connected ? "connected" : "not connected"))")
        }
    case "pause":
        _ = try Storage.configuration(at: paths)
        var until: Date?
        if let raw = arguments.values["--minutes"] {
            guard let minutes = Double(raw), minutes.isFinite, minutes > 0, minutes <= 525600 else {
                throw GuardError("Minutes must be a positive number no greater than 525600.")
            }
            until = Date().addingTimeInterval(minutes * 60)
        }
        let untilApp = arguments.values["--until-app"]
        if arguments.values["--minutes"] != nil && untilApp != nil {
            throw GuardError("Choose either --minutes or --until-app.")
        }
        if let untilApp, untilApp.isEmpty { throw GuardError("Pause requires a non-empty app name.") }
        try Storage.write(PauseState(paused: true, until: until, untilApp: untilApp), to: paths.pause)
        announceSettingsChange()
        if let untilApp {
            print("Restoration paused until \(untilApp) quits.")
        } else {
            print("Restoration paused\(until.map { " until \($0)" } ?? " until you run 'resume'").")
        }
    case "resume":
        _ = try Storage.configuration(at: paths)
        try Storage.write(PauseState(), to: paths.pause)
        announceSettingsChange()
        print("Restoration enabled. The helper checks within five seconds.")
    case "listening":
        _ = try Storage.configuration(at: paths)
        try Storage.write(PauseState(), to: paths.pause)
        announceSettingsChange()
        print("Listening profile: protection is on.")
    case "meeting":
        try useHeadset(paths: paths)
        print("Meeting profile: protection is paused and the headset microphone is selected.")
    case "reconnect":
        let last = (try? Storage.read(LastAudioDevice.self, from: paths.lastAudioDevice))?.name
            ?? BluetoothRadio.statusDevices().first(where: { $0.audio })?.name
        guard let last, !last.isEmpty else { throw GuardError("No previous audio headset is saved.") }
        try BluetoothRadio.connect(named: last)
        print("Connected \(last).")
    case "bluetooth":
        for device in BluetoothRadio.statusDevices() {
            print("\(device.name)\(device.connected ? " [connected]" : " [not connected]")\(device.audio ? " [audio]" : "")")
        }
    case "connect":
        guard let name = arguments.values["--name"], !name.isEmpty else {
            throw GuardError("Connect requires --name.")
        }
        try BluetoothRadio.connect(named: name)
        print("Connected \(name).")
    case "disconnect":
        guard let name = arguments.values["--name"], !name.isEmpty else {
            throw GuardError("Disconnect requires --name.")
        }
        try BluetoothRadio.disconnect(named: name)
        print("Disconnected \(name).")
    case "use-headset":
        try useHeadset(paths: paths)
    case "once":
        let config = try Storage.configuration(at: paths)
        let pause = resolvedPause(at: paths)
        let audio = try Audio.snapshot()
        switch Policy.decide(configuration: config, pause: pause, now: Date(), current: audio.input, devices: audio.devices) {
        case .restore(let id):
            let expectedUID = audio.devices.first(where: { $0.id == id })?.uid
            try Audio.setInput(id)
            Thread.sleep(forTimeInterval: 0.4)
            guard let expectedUID, try Audio.snapshot().input?.uid == expectedUID else {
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
        try? launchctlBootout(InstallationPaths.menuLabel)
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
