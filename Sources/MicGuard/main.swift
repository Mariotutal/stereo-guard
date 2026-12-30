import Darwin
import Foundation
import StereoGuardCore
import StereoGuardSystem

// The helper command. Parsing lives in Command, decisions in StereoGuardCore,
// and system access in StereoGuardSystem. This file only connects them.

func main() throws {
    let command = try Command.parse(Array(CommandLine.arguments.dropFirst()))
    if command == .help { print(Command.helpText); return }
    if command == .version { print(ProductVersion.current); return }
    guard geteuid() != 0 else { throw GuardError("Run as your normal user, without sudo.") }

    let paths = InstallationPaths()
    let audio = CoreAudioSystem()
    switch command {
    case .help, .version: break
    case .install(let root, let change): try install(root: root, change: change, audio: audio)
    case .configure(let change):
        let devices = change.volumeLock == .current ? try audio.snapshot().devices : []
        try Storage.updateConfiguration(at: paths) { try change.apply(to: &$0, devices: devices) }
        StereoGuardNotification.post(StereoGuardNotification.settingsChanged)
        print("Settings saved.")
    case .devices: try printDevices(audio)
    case .status(let json): try printStatus(paths: paths, audio: audio, json: json)
    case .pause(let minutes):
        let until = minutes.map { Date().addingTimeInterval($0 * 60) }
        try setPause(PauseState(paused: true, until: until), at: paths)
        print("Protection paused\(until.map { " until \($0.formatted(date: .abbreviated, time: .shortened))" } ?? " until you resume it").")
    case .pauseUntilApp(let app):
        guard RunningApp.isRunning(app, in: AppPresence.runningApps()) else {
            throw GuardError("\(app) is not running, so there is nothing to wait for.")
        }
        try setPause(PauseState(paused: true, untilApp: app), at: paths)
        print("Protection paused until \(app) quits.")
    case .togglePause:
        _ = try Storage.configuration(at: paths)
        let apps = AppPresence.runningApps()
        var paused = false
        try Storage.updatePause(at: paths) { current in
            paused = !current.isPaused(at: Date()) { RunningApp.isRunning($0, in: apps) }
            return PauseState(paused: paused)
        }
        StereoGuardNotification.post(StereoGuardNotification.settingsChanged)
        print(paused ? "Protection paused until you resume it." : "Protection is on.")
    case .resume, .listening:
        try setPause(PauseState(), at: paths)
        print(command == .listening ? "Listening profile: protection is on." : "Protection is on.")
    case .useHeadset, .meeting:
        let name = try useHeadset(paths: paths, audio: audio)
        print("\(command == .meeting ? "Meeting profile: protection" : "Protection") is paused and \(name) is the microphone.")
    case .bluetooth:
        for device in try BluetoothRadio.devices() {
            print("\(device.name)\(device.connected ? " [connected]" : " [not connected]")\(device.isAudio ? " [audio]" : "")")
            print("  ID: \(device.id)")
        }
    case .connect(let target): try changeConnection(target, to: true)
    case .disconnect(let target): try changeConnection(target, to: false)
    case .toggleConnection(let target): try changeConnection(target, to: nil)
    case .reconnect:
        guard let last = try? Storage.read(LastAudioDevice.self, from: paths.lastAudioDevice) else {
            throw GuardError("No previous audio headset is saved.")
        }
        let device = try BluetoothCatalog.find(last, in: BluetoothRadio.devices())
        try BluetoothRadio.setConnected(device, true)
        print("Connected \(device.name).")
    case .once: try restoreOnce(paths: paths, audio: audio)
    case .testInput:
        let configuration = try Storage.configuration(at: paths)
        guard let headset = try audio.snapshot().devices.first(where: { $0.hasInput && $0.isAlive && configuration.blocks($0) }) else {
            throw GuardError("No blocked headset microphone is available.")
        }
        try audio.setInput(headset.id)
        print("Selected \(headset.name) for testing. Active restoration should switch it back.")
    case .uninstall:
        try? LaunchService.bootout(InstallationPaths.menuLabel)
        try Installer(paths: paths).uninstall(service: LaunchService(paths: paths))
        StereoGuardNotification.post(StereoGuardNotification.stateChanged)
        print("Uninstalled. Current audio routing was not changed.")
    case .run:
        let runtime = GuardRuntime(paths: paths, audio: audio)
        runtime.start()
        withExtendedLifetime(runtime) { RunLoop.main.run() }
    }
}

func setPause(_ pause: PauseState, at paths: InstallationPaths) throws {
    _ = try Storage.configuration(at: paths)
    try Storage.updatePause(at: paths) { _ in pause }
    StereoGuardNotification.post(StereoGuardNotification.settingsChanged)
}

func install(root: String?, change: ConfigurationChange, audio: AudioSystem) throws {
    let stage = root.map { URL(fileURLWithPath: $0).standardizedFileURL }
    let paths = stage.map { InstallationPaths(home: $0) } ?? InstallationPaths()
    let configuration = try installConfiguration(paths: paths, staged: stage != nil, change: change, audio: audio)
    guard let binary = Bundle.main.executableURL?.resolvingSymlinksInPath() else {
        throw GuardError("Could not locate the helper to install.")
    }
    let service = LaunchService(paths: paths)
    try Installer(paths: paths).install(binary: binary, configuration: configuration,
                                       service: stage == nil ? service : nil, stageOnly: stage != nil)
    if stage == nil {
        try retireLegacyInstall(paths)
        StereoGuardNotification.post(StereoGuardNotification.stateChanged)
    }
    print(stage == nil ? "Installed and running; starts at login." : "Staged only. No login service or system audio settings changed.")
    print("Installed command: \(paths.executable.path)")
}

/// Nil keeps the existing settings file exactly as it is.
func installConfiguration(paths: InstallationPaths, staged: Bool, change: ConfigurationChange,
                          audio: AudioSystem) throws -> Configuration? {
    var configuration: Configuration
    if FileManager.default.fileExists(atPath: paths.configuration.path) {
        if change.isEmpty { return nil }
        configuration = try Storage.configuration(at: paths)
    } else if let preferred = change.preferred {
        configuration = try Configuration(preferredInputUID: preferred)
    } else if staged {
        throw GuardError("Staging requires an explicit preferred microphone UID.")
    } else if let legacy = try? Storage.read(Configuration.self, from: paths.legacyDirectory.appendingPathComponent("configuration.json")),
              !legacy.preferredInputUID.isEmpty {
        // Zone Vibe Mic Guard: carry the preferred microphone forward and use the Bluetooth-wide rule.
        configuration = try Configuration(preferredInputUID: legacy.preferredInputUID)
    } else {
        configuration = try Configuration.discover(in: audio.snapshot())
    }
    try change.apply(to: &configuration, devices: [])
    return configuration
}

/// Remove Zone Vibe Mic Guard only after Stereo Guard is ready. If the new
/// install fails, the previous helper stays in place.
func retireLegacyInstall(_ paths: InstallationPaths) throws {
    try LaunchService.bootout(InstallationPaths.legacyLabel)
    for url in [paths.legacyAgent, paths.legacyDirectory] where FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
    }
}

func useHeadset(paths: InstallationPaths, audio: AudioSystem) throws -> String {
    let configuration = try Storage.configuration(at: paths)
    guard let headset = HeadsetSelection.choose(in: try audio.snapshot(), configuration: configuration) else {
        throw GuardError("No headset microphone is available.")
    }
    // Pause first, so the helper does not undo the selection.
    let pause = PauseState(paused: true)
    let previous = try Storage.updatePause(at: paths) { _ in pause }
    do { try audio.setInput(headset.id) }
    catch {
        _ = try? Storage.updatePause(at: paths) { $0 == pause ? previous : $0 }
        throw error
    }
    StereoGuardNotification.post(StereoGuardNotification.settingsChanged)
    return headset.name
}

func changeConnection(_ target: BluetoothTarget, to connected: Bool?) throws {
    let device = try BluetoothCatalog.find(target, in: BluetoothRadio.devices())
    let now = try BluetoothRadio.setConnected(device, connected)
    print("\(now ? "Connected" : "Disconnected") \(device.name).")
}

func restoreOnce(paths: InstallationPaths, audio: AudioSystem) throws {
    let configuration = try Storage.configuration(at: paths)
    let apps = AppPresence.runningApps()
    if Storage.pause(at: paths).isPaused(at: Date(), isAppRunning: { RunningApp.isRunning($0, in: apps) }) {
        print("Paused; input unchanged.")
        return
    }
    switch Policy.decide(configuration: configuration, audio: try audio.snapshot()) {
    case .unchanged: print("Current input respected; no change required.")
    case .preferredUnavailable: throw GuardError("No preferred or fallback microphone is available; input unchanged.")
    case .restore(let device):
        try audio.setInput(device.id)
        Thread.sleep(forTimeInterval: 0.4)
        guard try audio.snapshot().input?.uid == device.uid else {
            throw GuardError("Core Audio did not confirm the requested microphone change.")
        }
        print("\(device.name) restored and verified.")
    }
}

func printDevices(_ audio: AudioSystem) throws {
    let snapshot = try audio.snapshot()
    for device in snapshot.devices where device.hasInput {
        let marks = [device.id == snapshot.inputID ? "current input" : nil, device.isBluetooth ? "Bluetooth" : nil,
                     device.isContinuity ? "Continuity" : nil, device.isAlive ? nil : "unavailable"].compactMap { $0 }
        print(device.name + marks.map { " [\($0)]" }.joined())
        print("  UID: \(device.uid)")
    }
    print("Output: \(snapshot.output?.name ?? "Unavailable")")
    print("Playback: \(PlaybackQuality.assess(output: snapshot.output).label)")
}

func printStatus(paths: InstallationPaths, audio: AudioSystem, json: Bool) throws {
    let bluetooth = (try? BluetoothRadio.devices().map(\.status)) ?? []
    let report = StatusComposer(paths: paths, audio: audio).compose(
        helperLoaded: LaunchService(paths: paths).isLoaded(), bluetooth: bluetooth, batteries: AccessoryBatteryReader.levels())
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
        return
    }
    print("Login service: \(report.helper)")
    print("Protection: \(report.protection.rawValue)")
    if let problem = report.protectionProblem { print("Problem: \(problem)") }
    print("Policy: \(report.policy == "paused" ? "PAUSED" : "enabled")")
    if let until = report.pausedUntil { print("Resumes at: \(until.formatted(date: .abbreviated, time: .shortened))") }
    if !report.pauseUntilApp.isEmpty { print("Resumes when \(report.pauseUntilApp) quits") }
    if !report.preferredUID.isEmpty {
        print("Preferred UID: \(report.preferredUID)")
        for (label, uids) in [("Fallback", report.fallbackUIDs), ("Allowed", report.allowedUIDs), ("Blocked", report.blockedUIDs)]
        where !uids.isEmpty { print("\(label) UIDs: \(uids.joined(separator: ", "))") }
        print("Bluetooth inputs: \(report.blockBluetooth ? "blocked" : "allowed")")
        print("Continuity inputs: \(report.blockContinuity ? "blocked" : "allowed")")
        print("Input volume lock: \(report.lockInputVolume ? "on" : "off")")
        print("Notifications: \(report.notifications ? "on" : "off")")
    }
    print("Helper: \(report.health)")
    print("Helper version: \(report.helperVersion.isEmpty ? "unknown" : report.helperVersion)")
    print("Input: \(report.input)\nOutput: \(report.output)")
    print("Playback: \(report.playbackSummary)")
    if !report.battery.isEmpty { print("Battery: \(report.battery)") }
    print("Apps using a microphone: \(report.clients.isEmpty ? "none" : report.clients.joined(separator: ", "))")
    if !report.callCause.isEmpty { print("Call mode: \(report.callCause)") }
    if !report.callAdvice.isEmpty { print("What to do: \(report.callAdvice)") }
    for device in report.bluetoothDevices where device.audio {
        print("Bluetooth: \(device.name) (\(device.connected ? "connected" : "not connected"))")
    }
}

do { try main() }
catch {
    FileHandle.standardError.write(Data("micguard: \(error)\n".utf8))
    exit(1)
}
