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
    @Test func testFallbackIsUsedWhenPreferredMicrophoneIsUnavailable() throws {
        let withFallback = try Configuration(preferredInputUID: builtIn.uid, fallbackInputUIDs: [external.uid])
        #expect(decide(headset, devices: [headset, external], configuration: withFallback) == .restore(3))
    }
    @Test func testAllowedHeadsetAndPreferredHeadsetAreRespected() throws {
        let allowed = try Configuration(preferredInputUID: builtIn.uid, allowedInputUIDs: [headset.uid])
        #expect(decide(headset, configuration: allowed) == .unchanged)
        let preferredHeadset = try Configuration(preferredInputUID: headset.uid)
        #expect(decide(headset, configuration: preferredHeadset) == .unchanged)
    }
    @Test func testContinuityIsBlockedOnlyWhenEnabled() throws {
        let phone = InputDevice(id: 5, uid: "iphone-mic", name: "iPhone Microphone", hasInput: true,
                                transport: Transport.continuityWireless)
        #expect(decide(phone, devices: [phone, builtIn]) == .unchanged)
        let blocked = try Configuration(preferredInputUID: builtIn.uid, blockContinuityInputs: true)
        #expect(decide(phone, devices: [phone, builtIn], configuration: blocked) == .restore(2))
    }
    @Test func testPauseAndExpiration() {
        let now = Date()
        #expect(decide(headset, pause: PauseState(paused: true)) == .paused)
        let timed = PauseState(paused: true, until: now.addingTimeInterval(60))
        #expect(decide(headset, pause: timed, now: now) == .paused)
        #expect(decide(headset, pause: timed, now: now.addingTimeInterval(60)) == .restore(2))
        let untilApp = PauseState(paused: true, untilApp: "zoom.us")
        #expect(untilApp.isPaused(at: now, untilAppRunning: true))
        #expect(!untilApp.isPaused(at: now, untilAppRunning: false))
    }
    @Test func testCallDiagnosisNamesTheAppAndLingeringCallMode() {
        let named = CallDiagnosis.explain(quality: .callMode, inputName: "MacBook Microphone",
                                          preferredName: "MacBook Microphone", clients: ["zoom.us"],
                                          inputIsPreferred: true)
        #expect(named.lingering)
        #expect(named.cause.contains("zoom.us"))
        #expect(named.advice.contains("System Default"))
        let active = CallDiagnosis.explain(quality: .callMode, inputName: "Zone Vibe 100",
                                           preferredName: "MacBook Microphone", clients: ["FaceTime"],
                                           inputIsPreferred: false)
        #expect(!active.lingering)
        #expect(active.cause.contains("FaceTime"))
        #expect(CallDiagnosis.explain(quality: .stereo, inputName: "MacBook Microphone",
                                      preferredName: "MacBook Microphone", clients: [],
                                      inputIsPreferred: true).cause.isEmpty)
        #expect(OutputFormat.label(sampleRate: 44100, channels: 2) == "44.1 kHz, 2 channels")
    }
    @Test func testInvalidAndUnsupportedConfigurationIsRejected() throws {
        #expect(throws: (any Error).self) { _ = try Configuration(preferredInputUID: "x", blockedInputUID: "x") }
        #expect(throws: (any Error).self) { _ = try Configuration(preferredInputUID: "") }
        let monitorOnly = try Configuration(preferredInputUID: builtIn.uid, blockBluetoothInputs: false)
        #expect(decide(headset, configuration: monitorOnly) == .unchanged)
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
        #expect(decoded.fallbackInputUIDs.isEmpty)
        #expect(!decoded.blockContinuityInputs)
        try decoded.validate()
    }
    @Test func testChoosingPreferredMicrophoneClearsFallbackAndAllowEntries() throws {
        var configuration = try Configuration(preferredInputUID: builtIn.uid,
                                              fallbackInputUIDs: [external.uid],
                                              allowedInputUIDs: [headset.uid])
        configuration.choosePreferred(external.uid)
        #expect(configuration.preferredInputUID == external.uid)
        #expect(configuration.fallbackInputUIDs.isEmpty)
        #expect(configuration.allowedInputUIDs == [headset.uid])
        try configuration.validate()
        configuration.choosePreferred(headset.uid)
        #expect(configuration.allowedInputUIDs.isEmpty)
        try configuration.validate()
    }
    @Test func testVolumeLockRequiresALevelBetweenZeroAndOne() throws {
        #expect(throws: (any Error).self) {
            _ = try Configuration(preferredInputUID: "mic", lockInputVolume: true)
        }
        _ = try Configuration(preferredInputUID: "mic", lockInputVolume: true, lockedInputVolume: 0.4)
    }
    @Test func testBluetoothCatalogParsesConnectedAndSavedDevices() {
        let text = """
        Bluetooth:
              Connected:
                  Zone Vibe 100:
                      Address: 00:11:22:33:44:55
                      Minor Type: Headset
              Not Connected:
                  LinkBuds S:
                      Address: 66:77:88:99:AA:BB
                      Minor Type: Headphones
        """
        let devices = BluetoothCatalog.parse(text)
        #expect(devices.contains(where: { $0.name == "Zone Vibe 100" && $0.connected && $0.isAudio }))
        #expect(devices.contains(where: { $0.name == "LinkBuds S" && !$0.connected && $0.isAudio }))
    }
    @Test func testRememberedMicrophonesStayVisibleWhenDisconnected() {
        let live = [StatusInput(name: builtIn.name, uid: builtIn.uid, bluetooth: false,
                                continuity: false, current: true, allowed: false)]
        let remembered = [KnownDevice(name: external.name, uid: external.uid, bluetooth: false, continuity: false)]
        let merged = DeviceMemory.merge(live: live, remembered: remembered, preferredUID: builtIn.uid,
                                        fallbackUIDs: [external.uid], allowedUIDs: [])
        #expect(merged.contains(where: { $0.uid == self.external.uid && !$0.available }))
    }
    @Test func testAccessoryBatteryParserReadsPmsetOutput() {
        let text = """
        Now drawing from 'AC Power'
         -InternalBattery-0 (id=1)\t100%; charged; 0:00 remaining present: true
         -MX Ergo (id=2)\t100%;
         -Zone Vibe 100 (id=3)\t60%; discharging present: true
        """
        let levels = AccessoryBattery.parse(text)
        #expect(levels["Zone Vibe 100"] == 60)
        #expect(levels["MX Ergo"] == 100)
        #expect(levels["InternalBattery-0"] == nil)
        #expect(AccessoryBattery.level(for: "Zone Vibe 100", in: levels) == 60)
    }
    @Test func testPlaybackQualityUsesBluetoothOutputFormat() {
        #expect(PlaybackQuality.assess(output: stereoOutput) == .stereo)
        #expect(PlaybackQuality.assess(output: callOutput) == .callMode)
        #expect(PlaybackQuality.assess(output: speakers) == .other)
        #expect(PlaybackQuality.assess(output: nil) == .unknown)
        #expect(PlaybackQuality.assess(output: headset) == .unknown)
    }
}
