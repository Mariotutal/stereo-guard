import Testing
import Foundation
@testable import MicGuardCore

@Suite final class PolicyTests {
    let headset = InputDevice(id: 1, uid: "headset-input", name: "Zone Vibe 100", hasInput: true,
                              transport: Transport.bluetooth, sampleRate: 16000, inputChannels: 1)
    let airpods = InputDevice(id: 4, uid: "airpods-input", name: "AirPods", hasInput: true,
                              transport: Transport.bluetoothLE, sampleRate: 16000, inputChannels: 1)
    let builtIn = InputDevice(id: 2, uid: "BuiltInMicrophoneDevice", name: "MacBook Microphone", hasInput: true,
                              transport: Transport.builtIn, sampleRate: 48000, inputChannels: 1)
    let external = InputDevice(id: 3, uid: "usb-mic", name: "USB mic", hasInput: true,
                               transport: Transport.usb, sampleRate: 48000, inputChannels: 2)
    let stereoOutput = InputDevice(id: 10, uid: "headset-output", name: "Zone Vibe 100", hasInput: false,
                                   hasOutput: true, transport: Transport.bluetooth, sampleRate: 44100, outputChannels: 2)
    let callOutput = InputDevice(id: 11, uid: "headset-output", name: "Zone Vibe 100", hasInput: false,
                                 hasOutput: true, transport: Transport.bluetooth, sampleRate: 16000, outputChannels: 1)
    let speakers = InputDevice(id: 12, uid: "BuiltInSpeakerDevice", name: "MacBook Speakers", hasInput: false,
                               hasOutput: true, transport: Transport.builtIn, sampleRate: 48000, outputChannels: 2)
    var config: Configuration { try! Configuration(preferredInputUID: builtIn.uid) }

    func decide(_ current: InputDevice?, devices: [InputDevice]? = nil, pause: PauseState = PauseState(),
                now: Date = Date(), configuration: Configuration? = nil) -> Decision {
        Policy.decide(configuration: configuration ?? config, pause: pause, now: now, current: current,
                      devices: devices ?? [headset, builtIn, external, airpods])
    }

    @Test func testBluetoothHeadsetAndAirPodsRestorePreferredMic() {
        #expect(decide(headset) == .restore(2))
        #expect(decide(airpods) == .restore(2))
    }
    @Test func testManualOtherMicAndNoDefaultAreRespected() {
        #expect(decide(external) == .unchanged)
        #expect(decide(builtIn) == .unchanged)
        #expect(decide(nil) == .unchanged)
    }
    @Test func testRenameAndChangingRuntimeIDsDoNotBreakConfiguredUID() {
        let renamed = InputDevice(id: 44, uid: headset.uid, name: "Renamed headset", hasInput: true,
                                  transport: Transport.bluetooth)
        let reconnected = InputDevice(id: 77, uid: builtIn.uid, name: builtIn.name, hasInput: true,
                                      transport: Transport.builtIn)
        #expect(decide(renamed, devices: [renamed, reconnected]) == .restore(77))
    }
    @Test func testExplicitBlockedUIDStillWorksWhenBluetoothBlockingIsOff() throws {
        let explicit = try Configuration(preferredInputUID: builtIn.uid, blockedInputUID: headset.uid,
                                         blockBluetoothInputs: false)
        #expect(decide(headset, configuration: explicit) == .restore(2))
        #expect(decide(airpods, configuration: explicit) == .unchanged)
    }
    @Test func testMissingDeadAndOutputOnlyPreferredDevicesDoNotCauseFallback() {
        #expect(decide(headset, devices: [headset, external]) == .preferredUnavailable)
        for device in [InputDevice(id: 2, uid: builtIn.uid, name: "dead", hasInput: true, isAlive: false),
                       InputDevice(id: 2, uid: builtIn.uid, name: "output", hasInput: false)] {
            #expect(decide(headset, devices: [headset, device]) == .preferredUnavailable)
        }
    }
    @Test func testPauseAndExpiration() {
        let now = Date()
        #expect(decide(headset, pause: PauseState(paused: true)) == .paused)
        let timed = PauseState(paused: true, until: now.addingTimeInterval(60))
        #expect(decide(headset, pause: timed, now: now) == .paused)
        #expect(decide(headset, pause: timed, now: now.addingTimeInterval(60)) == .restore(2))
    }
    @Test func testInvalidAndUnsupportedConfigurationIsRejected() throws {
        #expect(throws: (any Error).self) { _ = try Configuration(preferredInputUID: "x", blockedInputUID: "x") }
        #expect(throws: (any Error).self) { _ = try Configuration(preferredInputUID: "") }
        #expect(throws: (any Error).self) {
            _ = try Configuration(preferredInputUID: "mic", blockBluetoothInputs: false)
        }
    }
    @Test func testDiscoveryFindsBuiltInMicrophoneWithoutAHeadsetName() throws {
        #expect(try Configuration.discover(in: [headset, builtIn]) == config)
        #expect(try Configuration.discover(in: [builtIn]) == config)
        #expect(throws: (any Error).self) { _ = try Configuration.discover(in: [headset]) }
    }
    @Test func testLegacyConfigurationEnablesBluetoothBlocking() throws {
        let legacy = Data(#"{"version":1,"blockedInputUID":"headset-input","preferredInputUID":"BuiltInMicrophoneDevice"}"#.utf8)
        let decoded = try JSONDecoder().decode(Configuration.self, from: legacy)
        #expect(decoded.blockBluetoothInputs)
        #expect(decoded.preferredInputUID == "BuiltInMicrophoneDevice")
        try decoded.validate()
    }
    @Test func testPlaybackQualityUsesBluetoothOutputFormat() {
        #expect(PlaybackQuality.assess(output: stereoOutput) == .stereo)
        #expect(PlaybackQuality.assess(output: callOutput) == .callMode)
        #expect(PlaybackQuality.assess(output: speakers) == .other)
        #expect(PlaybackQuality.assess(output: nil) == .unknown)
        #expect(PlaybackQuality.assess(output: headset) == .unknown)
    }
}
