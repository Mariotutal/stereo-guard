import Foundation
import Testing
@testable import StereoGuardCore

@Suite struct StatusTests {
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let mic = AudioDevice(id: 1, uid: "mic", name: "Mac Mic", hasInput: true, transport: Transport.builtIn)
    let headsetMic = AudioDevice(id: 2, uid: "hs:input", name: "Headset", hasInput: true, transport: Transport.bluetooth)

    func output(call: Bool) -> AudioDevice {
        AudioDevice(id: 3, uid: "hs:output", name: "Headset", hasInput: false, hasOutput: true, transport: Transport.bluetooth,
                    sampleRate: call ? 16000 : 44100, outputChannels: call ? 1 : 2)
    }

    /// A report at `seconds` after t0.
    func report(_ seconds: TimeInterval, call: Bool = false, headsetInput: Bool = false, restored: TimeInterval? = nil,
                paused: Bool = false, alive: Bool = true, version: String? = ProductVersion.current, state: String = "active",
                battery: Int? = nil, clients: [MicrophoneClient] = [], allowed: [String] = []) -> StatusReport {
        let now = Self.t0.addingTimeInterval(seconds)
        var sources = StatusSources()
        sources.installed = true
        sources.helperAlive = alive
        sources.configuration = try! Configuration(preferredInputUID: "mic", allowedInputUIDs: allowed)
        sources.pause = PauseState(paused: paused)
        sources.health = Health(state: state, message: "m",
                                lastRestore: restored.map { RestoreRecord(at: Self.t0.addingTimeInterval($0), microphone: "Mac Mic") },
                                checkedAt: now, helperVersion: version)
        sources.audio = AudioSnapshot(devices: [mic, headsetMic, output(call: call)], inputID: headsetInput ? 2 : 1, outputID: 3)
        if let battery { sources.batteries = ["Headset": battery] }
        sources.clients = clients
        return StatusReport(sources, now: now)
    }

    @Test func titleShowsProtectionBeforePlayback() {
        #expect(report(0).title == "Stereo")
        #expect(report(0, call: true).title == "Call")
        #expect(report(0, paused: true).title == "Paused")
        #expect(report(0, alive: false).title == "Off")
        #expect(report(0, version: nil).title == "Update")
        #expect(report(0, version: "0.7.0").protection == .needsUpdate)
        #expect(report(0, state: "error").title == "Check")
        #expect(report(0, state: "restoring").protection == .protecting)
        #expect(StatusReport(StatusSources()).title == "Off")
    }

    @Test func staleHealthIsNotProtection() {
        var sources = StatusSources()
        sources.installed = true; sources.helperAlive = true
        sources.configuration = try! Configuration(preferredInputUID: "mic")
        sources.health = Health(state: "active", message: "", checkedAt: Self.t0)
        #expect(StatusReport(sources, now: Self.t0.addingTimeInterval(44)).protection == .protecting)
        #expect(StatusReport(sources, now: Self.t0.addingTimeInterval(46)).protection == .failing)
    }

    @Test func jsonKeepsTheKeysScriptsUse() throws {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(report(0, call: true))) as! [String: Any]
        for key in ["product", "policy", "input", "output", "quality", "qualityDetail", "clients", "health", "helper",
                    "preferredUID", "fallbackUIDs", "allowedUIDs", "blockBluetooth", "blockContinuity", "lockInputVolume",
                    "battery", "notifications", "inputs", "bluetoothDevices", "outputFormat", "callCause", "callAdvice",
                    "lingeringCall", "pauseUntilApp", "lastAudioDevice", "batteryPercent"] {
            #expect(object[key] != nil, "missing \(key)")
        }
        #expect(object["quality"] as? String == "callMode")
    }

    @Test func diagnosisWaitsForPlaybackToSettleAndNamesTheHeadsetUser() {
        #expect(!report(3, call: true, restored: 0).lingeringCall)
        #expect(report(6, call: true, restored: 0).lingeringCall)
        #expect(!report(6, restored: 0).lingeringCall)
        let clients = [MicrophoneClient(name: "Notes", usesHeadset: false, isApp: true),
                       MicrophoneClient(name: "Zoom", usesHeadset: true, isApp: true)]
        let named = report(6, call: true, clients: clients)
        #expect(named.callCause.contains("Zoom") && !named.callCause.contains("Notes"))
        #expect(named.pausableClient?.name == "Zoom")
        #expect(report(0, clients: [MicrophoneClient(name: "Process 12")]).pausableClient == nil)
        #expect(OutputFormat.label(sampleRate: 44100, channels: 2) == "44.1 kHz, 2 channels")
    }

    @Test func helperProcessesAreReportedAsTheirApp() {
        let apps = [RunningApp(name: "Chrome", bundleID: "com.google.Chrome"), RunningApp(name: "Chrome Helper", bundleID: "com.google.Chrome.helper")]
        #expect(RunningApp.owner(ofBundleID: "com.google.Chrome.helper.renderer", in: apps)?.name == "Chrome")
        #expect(RunningApp.owner(ofBundleID: "com.google.ChromeOther", in: apps) == nil)
    }

    // MARK: Notices

    func run(_ reports: [(TimeInterval, StatusReport)]) -> [Notice] {
        var tracker = NoticeTracker()
        return reports.flatMap { tracker.observe($0.1, now: Self.t0.addingTimeInterval($0.0)) }
    }

    @Test func meetingProfileAndPausesAreSilent() {
        #expect(run([0, 1, 5, 30].map { ($0, report($0, call: $0 > 0, headsetInput: $0 > 0, paused: $0 > 0)) }).isEmpty)
    }

    @Test func normalRestoreGivesOnlyTheRestoredNotice() {
        let notices = run([(0, report(0)), (1, report(1, call: true, headsetInput: true)), (1.5, report(1.5, call: true, restored: 1.4)),
                           (4, report(4, call: true, restored: 1.4)), (5, report(5, restored: 1.4)), (20, report(20, restored: 1.4))])
        #expect(notices == [.restored(microphone: "Mac Mic")])
    }

    @Test func lingeringCallIsAnnouncedOnceAfterSettling() {
        var tracker = NoticeTracker()
        #expect(tracker.observe(report(0), now: Self.t0).isEmpty)
        #expect(tracker.observe(report(1, call: true), now: Self.t0.addingTimeInterval(1)).isEmpty)
        #expect(tracker.nextCheck == Self.t0.addingTimeInterval(6))
        let notices = tracker.observe(report(6, call: true), now: Self.t0.addingTimeInterval(6))
        #expect(notices.count == 1 && notices[0].title == "Call mode is still on")
        #expect(tracker.observe(report(20, call: true), now: Self.t0.addingTimeInterval(20)).isEmpty)
    }

    @Test func sustainedDropIsAnnouncedUnlessTheMicrophoneWasChosen() {
        let drop = [0.0, 1, 3, 9].map { ($0, report($0, call: $0 > 0, headsetInput: $0 > 0)) }
        #expect(run(drop).map(\.title) == ["Playback dropped to Call"])
        let chosen = [0.0, 1, 3, 9].map { ($0, report($0, call: $0 > 0, headsetInput: $0 > 0, allowed: ["hs:input"])) }
        #expect(run(chosen).isEmpty)
    }

    @Test func anOldRestoreIsNotAnnouncedAtLaunch() {
        #expect(run([(0, report(0, restored: -100)), (1, report(1, restored: -100))]).isEmpty)
    }

    @Test func lowBatteryWarnsOncePerDischarge() {
        let levels = [30, 20, 18, 22, 19, 60, 15]
        let notices = run(levels.enumerated().map { (Double($0.offset), report(Double($0.offset), battery: $0.element)) })
        #expect(notices == [.lowBattery(device: "Headset", percent: 20), .lowBattery(device: "Headset", percent: 15)])
    }

    @Test func stoppedHelperIsAnnouncedButARestartIsNot() {
        #expect(run([(0, report(0)), (1, report(1, alive: false)), (3, report(3))]).isEmpty)
        #expect(run([(0, report(0)), (1, report(1, alive: false)), (11, report(11, alive: false)), (30, report(30, alive: false))])
            == [.protectionStopped])
    }

    // MARK: Commands and menu settings

    @Test func everyCommandSurvivesTheCommandLine() throws {
        let change = ConfigurationChange {
            $0.preferred = "p"; $0.fallbacks = []; $0.allowed = ["a"]; $0.addFallbacks = ["x", "y"]; $0.removeBlocked = ["z"]
            $0.blockBluetooth = false; $0.blockContinuity = true; $0.notifications = false; $0.volumeLock = .level(0.5)
        }
        let commands: [Command] = [
            .help, .version, .install(stageRoot: "/tmp/a b", change: ConfigurationChange { $0.preferred = "p" }),
            .install(stageRoot: nil, change: ConfigurationChange()), .devices, .configure(change),
            .configure(ConfigurationChange { $0.volumeLock = .current }), .configure(ConfigurationChange { $0.volumeLock = .off }),
            .status(json: true), .status(json: false), .pause(minutes: nil), .pause(minutes: 15), .pauseUntilApp("zoom.us"),
            .togglePause, .resume, .listening, .meeting, .useHeadset, .bluetooth, .connect(.id("ab12")), .disconnect(.name("My Buds")),
            .toggleConnection(.name("My Buds")), .reconnect, .once, .testInput, .uninstall, .run,
        ]
        for command in commands { #expect(try Command.parse(command.arguments) == command) }
    }

    @Test(arguments: [
        ["nope"], ["status", "--xml"], ["resume", "extra"], ["configure"], ["pause", "--minutes", "0"], ["pause", "--minutes", "nan"],
        ["pause", "--minutes", "5", "--until-app", "x"], ["configure", "--block-bluetooth", "--allow-bluetooth"],
        ["configure", "--lock-input-volume", "2"], ["connect"], ["connect", "--name", "a", "--id", "b"],
        ["configure", "--preferred-input-uid"], ["configure", "--preferred-input-uid", "a", "--preferred-input-uid", "b"],
    ])
    func invalidArgumentsAreRejected(_ arguments: [String]) {
        #expect(throws: GuardError.self) { _ = try Command.parse(arguments) }
    }

    @Test func versionsCompareNumerically() {
        #expect(ProductVersion.isOlder(nil))
        #expect(ProductVersion.isOlder("0.9.0", than: "0.10.0"))
        #expect(!ProductVersion.isOlder(ProductVersion.current))
    }

    @Test func menuSettingsFrom070KeepLoginChoiceAndNamedShortcuts() throws {
        let json = Data(#"{"menuLoginEnabled":false,"deviceShortcuts":{"Buds":{"keyCode":11,"control":true,"option":true,"command":true,"shift":false}}}"#.utf8)
        var settings = try JSONDecoder().decode(MenuSettings.self, from: json)
        #expect(!settings.menuLoginEnabled)
        let buds = StatusBluetooth(id: "0123456789ab", name: "Buds", connected: false, audio: true)
        let shortcut = MenuShortcut(keyCode: 11)
        #expect(settings.shortcut(for: buds) == shortcut)
        #expect(settings.conflict(with: shortcut, owner: .pause, deviceNames: [:]) != nil)
        #expect(settings.conflict(with: shortcut, owner: .device(buds), deviceNames: [:]) == nil)
        #expect(settings.conflict(with: .defaultPause, owner: .headset, deviceNames: [:]) == "Pause or resume")
        settings.setShortcut(shortcut, for: buds)
        #expect(settings.deviceShortcuts == ["0123456789ab": shortcut])
        settings.setShortcut(nil, for: buds)
        #expect(settings.deviceShortcuts.isEmpty)
    }
}
