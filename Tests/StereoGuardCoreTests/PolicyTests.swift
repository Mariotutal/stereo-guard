import Testing
import Foundation
@testable import StereoGuardCore

@Suite final class PolicyTests {
    let headset = AudioDevice(id: 1, uid: "headset-input", name: "Zone Vibe 100", hasInput: true,
                              transport: Transport.bluetooth, sampleRate: 16000, inputChannels: 1)
    let airpods = AudioDevice(id: 4, uid: "airpods-input", name: "AirPods", hasInput: true,
                              transport: Transport.bluetoothLE, sampleRate: 16000, inputChannels: 1)
    let builtIn = AudioDevice(id: 2, uid: "BuiltInMicrophoneDevice", name: "MacBook Microphone", hasInput: true,
                              transport: Transport.builtIn, sampleRate: 48000, inputChannels: 1)
    let external = AudioDevice(id: 3, uid: "usb-mic", name: "USB mic", hasInput: true,
                               transport: Transport.usb, sampleRate: 48000, inputChannels: 2)
    let stereoOutput = AudioDevice(id: 10, uid: "headset-output", name: "Zone Vibe 100", hasInput: false,
                                   hasOutput: true, transport: Transport.bluetooth, sampleRate: 44100, outputChannels: 2)
    let callOutput = AudioDevice(id: 11, uid: "headset-output", name: "Zone Vibe 100", hasInput: false,
                                 hasOutput: true, transport: Transport.bluetooth, sampleRate: 16000, outputChannels: 1)
    let speakers = AudioDevice(id: 12, uid: "BuiltInSpeakerDevice", name: "MacBook Speakers", hasInput: false,
                               hasOutput: true, transport: Transport.builtIn, sampleRate: 48000, outputChannels: 2)
    var config: Configuration { try! Configuration(preferredInputUID: builtIn.uid) }

    func decide(_ current: AudioDevice?, devices: [AudioDevice]? = nil, configuration: Configuration? = nil) -> UInt32? {
        let all = (devices ?? [headset, builtIn, external, airpods]) + (current.map { [$0] } ?? [])
        let audio = AudioSnapshot(devices: all, inputID: current?.id ?? 0, outputID: 0)
        switch Policy.decide(configuration: configuration ?? config, audio: audio) {
        case .restore(let device): return device.id
        case .unchanged: return nil
        case .preferredUnavailable: return 0
        }
    }

    @Test func testBluetoothHeadsetAndAirPodsRestorePreferredMic() {
        #expect(decide(headset) == 2)
        #expect(decide(airpods) == 2)
    }
    @Test func testManualOtherMicAndNoDefaultAreRespected() {
        #expect(decide(external) == nil)
        #expect(decide(builtIn) == nil)
        #expect(decide(nil) == nil)
    }
    @Test func testRenameAndChangingRuntimeIDsDoNotBreakConfiguredUID() {
        let renamed = AudioDevice(id: 44, uid: headset.uid, name: "Renamed headset", hasInput: true,
                                  transport: Transport.bluetooth)
        let reconnected = AudioDevice(id: 77, uid: builtIn.uid, name: builtIn.name, hasInput: true,
                                      transport: Transport.builtIn)
        #expect(decide(renamed, devices: [renamed, reconnected]) == 77)
    }
    @Test func testExplicitBlockedUIDStillWorksWhenBluetoothBlockingIsOff() throws {
        let explicit = try Configuration(preferredInputUID: builtIn.uid, blockedInputUIDs: [headset.uid],
                                         blockBluetoothInputs: false)
        #expect(decide(headset, configuration: explicit) == 2)
        #expect(decide(airpods, configuration: explicit) == nil)
    }
    @Test func testMissingDeadAndOutputOnlyPreferredDevicesDoNotCauseFallback() {
        #expect(decide(headset, devices: [headset, external]) == 0)
        for device in [AudioDevice(id: 2, uid: builtIn.uid, name: "dead", hasInput: true, isAlive: false),
                       AudioDevice(id: 2, uid: builtIn.uid, name: "output", hasInput: false)] {
            #expect(decide(headset, devices: [headset, device]) == 0)
        }
    }
    @Test func testFallbackIsUsedWhenPreferredMicrophoneIsUnavailable() throws {
        let withFallback = try Configuration(preferredInputUID: builtIn.uid, fallbackInputUIDs: [external.uid])
        #expect(decide(headset, devices: [headset, external], configuration: withFallback) == 3)
    }
    @Test func testAllowedHeadsetAndPreferredHeadsetAreRespected() throws {
        let allowed = try Configuration(preferredInputUID: builtIn.uid, allowedInputUIDs: [headset.uid])
        #expect(decide(headset, configuration: allowed) == nil)
        let preferredHeadset = try Configuration(preferredInputUID: headset.uid)
        #expect(decide(headset, configuration: preferredHeadset) == nil)
    }
    @Test func testContinuityIsBlockedOnlyWhenEnabled() throws {
        let phone = AudioDevice(id: 5, uid: "iphone-mic", name: "iPhone Microphone", hasInput: true,
                                transport: Transport.continuityWireless)
        #expect(decide(phone, devices: [phone, builtIn]) == nil)
        let blocked = try Configuration(preferredInputUID: builtIn.uid, blockContinuityInputs: true)
        #expect(decide(phone, devices: [phone, builtIn], configuration: blocked) == 2)
    }
    @Test func testPauseEndsAtItsTimeOrWhenTheAppQuits() {
        let now = Date()
        #expect(PauseState(paused: true).isPaused(at: now) { _ in false })
        let timed = PauseState(paused: true, until: now.addingTimeInterval(60))
        #expect(timed.isPaused(at: now) { _ in false })
        #expect(!timed.isPaused(at: now.addingTimeInterval(60)) { _ in false })
        let untilApp = PauseState(paused: true, untilApp: "zoom.us")
        #expect(untilApp.isPaused(at: now) { $0 == "zoom.us" })
        #expect(!untilApp.isPaused(at: now) { _ in false })
    }
    @Test func testInvalidAndUnsupportedConfigurationIsRejected() throws {
        #expect(throws: (any Error).self) { _ = try Configuration(preferredInputUID: "x", blockedInputUIDs: ["x"]) }
        #expect(throws: (any Error).self) { _ = try Configuration(preferredInputUID: "") }
        let monitorOnly = try Configuration(preferredInputUID: builtIn.uid, blockBluetoothInputs: false)
        #expect(decide(headset, configuration: monitorOnly) == nil)
    }
    @Test func testDiscoveryPrefersBuiltInThenCurrentThenOnlyMicrophone() throws {
        func discover(_ devices: [AudioDevice], current: UInt32 = 0) throws -> String {
            try Configuration.discover(in: AudioSnapshot(devices: devices, inputID: current, outputID: 0)).preferredInputUID
        }
        #expect(try discover([headset, builtIn, external], current: 3) == builtIn.uid)
        // A Mac without a built-in microphone can still be set up.
        #expect(try discover([headset, external]) == external.uid)
        let second = AudioDevice(id: 9, uid: "usb-2", name: "USB 2", hasInput: true, transport: Transport.usb)
        #expect(try discover([external, second], current: 9) == second.uid)
        #expect(throws: (any Error).self) { _ = try discover([external, second]) }
        #expect(throws: (any Error).self) { _ = try discover([headset], current: 1) }
    }
    @Test func testLegacyConfigurationEnablesBluetoothBlocking() throws {
        let legacy = Data(#"{"version":1,"blockedInputUID":"headset-input","preferredInputUID":"BuiltInMicrophoneDevice"}"#.utf8)
        let decoded = try JSONDecoder().decode(Configuration.self, from: legacy)
        #expect(decoded.blockBluetoothInputs)
        #expect(decoded.preferredInputUID == "BuiltInMicrophoneDevice")
        #expect(decoded.fallbackInputUIDs.isEmpty)
        #expect(!decoded.blockContinuityInputs)
        #expect(decoded.blockedInputUIDs == ["headset-input"])
        try decoded.validate()
        let saved = try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(decoded))
        #expect(saved == decoded)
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
    @Test func testSettingsFromANewerVersionAreNamedAsSuch() {
        let newer = Data(#"{"version":99,"preferredInputUID":"mic"}"#.utf8)
        #expect { _ = try JSONDecoder().decode(Configuration.self, from: newer) } throws: { "\($0)".contains("newer") }
    }
    @Test func testEditsAreAbsoluteAndKeepListsConsistent() throws {
        var configuration = try Configuration(preferredInputUID: "mic")
        func apply(_ build: (inout ConfigurationChange) -> Void) throws {
            try ConfigurationChange(build).apply(to: &configuration, devices: [builtIn])
        }
        try apply { $0.addFallbacks = ["a"] }
        try apply { $0.addFallbacks = ["b"] }
        try apply { $0.addFallbacks = ["b", "mic"] }
        #expect(configuration.fallbackInputUIDs == ["a", "b"])
        try apply { $0.addBlocked = ["a"] }
        #expect(configuration.fallbackInputUIDs == ["b"] && configuration.blockedInputUIDs == ["a"])
        try apply { $0.addAllowed = ["a"] }
        #expect(configuration.allowedInputUIDs == ["a"] && configuration.blockedInputUIDs.isEmpty)
        try apply { $0.removeAllowed = ["a"]; $0.fallbacks = [] }
        #expect(configuration.allowedInputUIDs.isEmpty && configuration.fallbackInputUIDs.isEmpty)
        #expect(throws: (any Error).self) { try apply { $0.volumeLock = .current } }
    }
    @Test func testUseHeadsetNeverPicksAnIPhoneAndPrefersTheCurrentOutput() throws {
        let phone = AudioDevice(id: 5, uid: "iphone", name: "iPhone Microphone", hasInput: true, transport: Transport.continuityWireless)
        let blocking = try Configuration(preferredInputUID: builtIn.uid, blockContinuityInputs: true)
        #expect(HeadsetSelection.choose(in: AudioSnapshot(devices: [phone, builtIn], inputID: 2, outputID: 0), configuration: blocking) == nil)
        let a = AudioDevice(id: 20, uid: "00-00-00-00-00-0A:input", name: "Same", hasInput: true, transport: Transport.bluetooth)
        let b = AudioDevice(id: 21, uid: "00-00-00-00-00-0B:input", name: "Same", hasInput: true, transport: Transport.bluetooth)
        let out = AudioDevice(id: 22, uid: "00-00-00-00-00-0B:output", name: "Same", hasInput: false, hasOutput: true, transport: Transport.bluetooth)
        #expect(HeadsetSelection.choose(in: AudioSnapshot(devices: [a, b, out], inputID: 0, outputID: 22), configuration: config)?.id == 21)
    }
    @Test func testBluetoothCatalogReadsJSONAndKeepsDevicesWithTheSameName() throws {
        let json = Data(#"""
        {"SPBluetoothDataType":[{"controller_properties":{},
          "device_connected":[{"Zone Vibe 100":{"device_address":"00:00:00:00:00:0A","device_minorType":"Headset"}},
                              {"Mouse":{"device_address":"00:00:00:00:00:0C","device_minorType":"Mouse"}}],
          "device_not_connected":[{"Buds":{"device_address":"00:00:00:00:00:0B","device_services":"0x1 < HFP A2DP >"}},
                                  {"Buds":{"device_address":"00:00:00:00:00:0D","device_minorType":"Headphones"}}]}]}
        """#.utf8)
        let devices = try BluetoothCatalog.parse(json)
        #expect(devices.count == 4)
        #expect(devices.filter { $0.name == "Buds" && !$0.connected && $0.isAudio }.count == 2)
        #expect(devices.contains { $0.name == "Mouse" && $0.connected && !$0.isAudio })
        #expect(Set(devices.map(\.id)).count == 4)
        #expect(!devices.contains { $0.id.contains("000000") })
        #expect(throws: (any Error).self) { _ = try BluetoothCatalog.find(.name("Buds"), in: devices) }
        let last = LastAudioDevice(name: "Buds", uid: "00-00-00-00-00-0D:output")
        #expect(try BluetoothCatalog.find(last, in: devices).address.hasSuffix("0D"))
        #expect(try BluetoothCatalog.find(LastAudioDevice(name: "Zone Vibe 100"), in: devices).connected)
        #expect(throws: (any Error).self) { _ = try BluetoothCatalog.parse(Data("Bluetooth:".utf8)) }
    }
    @Test func testRememberedMicrophonesStayVisibleWhenDisconnected() throws {
        let live = [StatusInput(name: builtIn.name, uid: builtIn.uid, bluetooth: false,
                                continuity: false, current: true, allowed: false)]
        let remembered = [KnownDevice(name: external.name, uid: external.uid, bluetooth: false, continuity: false)]
        let configuration = try Configuration(preferredInputUID: builtIn.uid, fallbackInputUIDs: [external.uid])
        let merged = DeviceMemory.merge(live: live, remembered: remembered, configuration: configuration)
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
