import Foundation
import Testing
import StereoGuardCore
@testable import StereoGuardSystem

private final class FakeAudio: AudioSystem {
    var devices: [AudioDevice]
    var inputID: UInt32
    var outputID: UInt32 = 3
    var setInputs: [UInt32] = []
    var volumes: [UInt32: Float] = [:]
    /// False imitates an app that immediately takes the input back.
    var accepts = true
    var fails = false
    var beforeInputRead: (() -> Void)?

    init(devices: [AudioDevice], inputID: UInt32) { self.devices = devices; self.inputID = inputID }

    func snapshot() throws -> AudioSnapshot {
        if fails { throw GuardError("Audio is restarting.") }
        return AudioSnapshot(devices: devices, inputID: inputID, outputID: outputID)
    }
    func defaultInputID() throws -> UInt32 { beforeInputRead?(); return inputID }
    func setInput(_ id: UInt32) throws { setInputs.append(id); if accepts { inputID = id } }
    func setInputVolume(_ id: UInt32, _ volume: Float) throws { volumes[id] = volume }
    func inputClients(devices: [AudioDevice], runningApps: [RunningApp]) -> [MicrophoneClient] {
        Issue.record("Enforcement must not read the client list.")
        return []
    }
}

/// Drives the helper's real check loop with a fake audio system and clock.
@Suite final class GuardRuntimeTests {
    let paths: InstallationPaths
    private let audio: FakeAudio
    var apps: [RunningApp] = []
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    lazy var runtime = GuardRuntime(paths: paths, audio: audio, runningApps: { [unowned self] in self.apps })

    init() throws {
        paths = InstallationPaths(home: FileManager.default.temporaryDirectory.appendingPathComponent("sg-runtime-\(UUID())"))
        audio = FakeAudio(devices: [
            AudioDevice(id: 1, uid: "mic", name: "Mac Mic", hasInput: true, transport: Transport.builtIn, inputVolume: 0.9),
            AudioDevice(id: 2, uid: "hs:input", name: "Headset", hasInput: true, transport: Transport.bluetooth, inputVolume: 0.9),
            AudioDevice(id: 3, uid: "hs:output", name: "Headset", hasInput: false, hasOutput: true, transport: Transport.bluetooth,
                        sampleRate: 44100, outputChannels: 2),
            AudioDevice(id: 4, uid: "usb", name: "USB", hasInput: true, transport: Transport.usb, inputVolume: 0.9),
        ], inputID: 1)
        try save { _ in }
    }
    deinit { try? FileManager.default.removeItem(at: paths.home) }

    func save(_ change: (inout Configuration) -> Void) throws {
        var configuration = try Configuration(preferredInputUID: "mic")
        change(&configuration)
        try Storage.write(configuration, to: paths.configuration)
    }
    func check(_ seconds: TimeInterval) { runtime.check(now: t0.addingTimeInterval(seconds)) }
    func health() throws -> Health { try Storage.read(Health.self, from: paths.health) }

    @Test func restoresVerifiesAndRecordsTheRestore() throws {
        audio.inputID = 2
        check(0)
        #expect(audio.setInputs == [1])
        #expect(try health().restoreCount == 0)
        check(0.1)
        #expect(audio.setInputs == [1])
        check(0.4)
        let result = try health()
        #expect(result.state == "active" && result.restoreCount == 1)
        #expect(result.lastRestore?.microphone == "Mac Mic")
        #expect(result.helperVersion == ProductVersion.current)
        // A restarted helper continues the count, so the menu sees no false event.
        let restarted = GuardRuntime(paths: paths, audio: audio, runningApps: { [] })
        restarted.check(now: t0.addingTimeInterval(1))
        #expect(try health().restoreCount == 1 && health().lastRestore == result.lastRestore)
    }

    @Test func backsOffWhenTheChangeDoesNotStick() throws {
        audio.inputID = 2; audio.accepts = false
        var attempts: [Double] = []
        for tick in 0..<200 {
            let before = audio.setInputs.count
            check(Double(tick) * 0.5)
            if audio.setInputs.count > before { attempts.append(Double(tick) * 0.5) }
        }
        #expect(try health().state == "error" || health().state == "restoring")
        #expect(attempts.count > 3 && attempts.count < 12)
        let gaps = zip(attempts.dropFirst(), attempts).map { $0 - $1 }
        #expect(gaps.last! > gaps.first!)
        audio.accepts = true
        check(200); check(201)
        #expect(audio.inputID == 1)
        #expect(try health().state == "active")
    }

    @Test func aManualChoiceDuringTheCheckWins() {
        audio.inputID = 2
        audio.beforeInputRead = { [audio] in audio.inputID = 4 }
        check(0)
        #expect(audio.setInputs.isEmpty)
    }

    @Test func aPauseDuringTheCheckWins() throws {
        audio.inputID = 2
        audio.beforeInputRead = { [paths] in try? Storage.write(PauseState(paused: true), to: paths.pause) }
        check(0)
        #expect(audio.setInputs.isEmpty)
    }

    @Test func pauseUntilAppEndsForGoodWhenTheAppQuits() throws {
        apps = [RunningApp(name: "Zoom", bundleID: "us.zoom.xos")]
        try Storage.write(PauseState(paused: true, untilApp: "Zoom"), to: paths.pause)
        audio.inputID = 2
        check(0)
        #expect(audio.setInputs.isEmpty)
        #expect(try health().state == "paused")
        apps = []
        check(5)
        #expect(audio.setInputs == [1])
        #expect(Storage.pause(at: paths) == PauseState())
    }

    @Test func damagedPauseFileKeepsProtecting() throws {
        try Data("x".utf8).write(to: paths.pause)
        audio.inputID = 2
        check(0)
        #expect(audio.setInputs == [1])
    }

    @Test func audioFailureIsReportedAndRecovers() throws {
        audio.fails = true
        check(0)
        #expect(try health().state == "error")
        audio.fails = false; audio.inputID = 2
        check(2)
        #expect(audio.setInputs == [1])
    }

    @Test func volumeLockAppliesOnlyToThePreferredMicrophone() throws {
        try save { $0.lockInputVolume = true; $0.lockedInputVolume = 0.5 }
        check(0)
        #expect(audio.volumes == [1: 0.5])
        audio.volumes = [:]; audio.inputID = 4
        check(1)
        #expect(audio.volumes.isEmpty)
    }

    @Test func remembersDevicesWithoutTheMenuEvenWhilePaused() throws {
        try Storage.write(PauseState(paused: true), to: paths.pause)
        check(0)
        #expect(try Storage.read([KnownDevice].self, from: paths.knownDevices).count == 3)
        #expect(try Storage.read(LastAudioDevice.self, from: paths.lastAudioDevice).name == "Headset")
    }

    @Test func statusWritesNothing() throws {
        check(0)
        let before = try FileManager.default.contentsOfDirectory(atPath: paths.directory.path).sorted()
        let dates = try before.map { try modified($0) }
        struct Quiet: AudioSystem {
            func snapshot() throws -> AudioSnapshot { AudioSnapshot(devices: [], inputID: 0, outputID: 0) }
            func defaultInputID() throws -> UInt32 { 0 }
            func setInput(_ id: UInt32) throws { Issue.record("Status changed the input.") }
            func setInputVolume(_ id: UInt32, _ volume: Float) throws { Issue.record("Status changed the volume.") }
            func inputClients(devices: [AudioDevice], runningApps: [RunningApp]) -> [MicrophoneClient] { [] }
        }
        let report = StatusComposer(paths: paths, audio: Quiet()).compose()
        #expect(report.lastAudioDevice == "Headset" && !report.lastAudioDeviceConnected)
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.directory.path).sorted() == before)
        #expect(try before.map { try modified($0) } == dates)
    }
    private func modified(_ name: String) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: paths.directory.appendingPathComponent(name).path)[.modificationDate] as? Date
    }

    @Test func subprocessTimesOutAndKeepsStreamsApart() throws {
        let result = try Subprocess.run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"])
        #expect(result.status == 3 && result.outputText == "out\n" && result.errorText == "err\n")
        let start = Date()
        #expect(throws: (any Error).self) { _ = try Subprocess.run("/bin/sleep", ["30"], timeout: 0.3) }
        #expect(Date().timeIntervalSince(start) < 5)
    }
}
