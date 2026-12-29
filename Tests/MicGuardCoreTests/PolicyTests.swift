import Testing
import Foundation
@testable import MicGuardCore

@Suite final class PolicyTests {
    let headset = InputDevice(id: 1, uid: "headset-input", name: "Zone Vibe 100", hasInput: true)
    let builtIn = InputDevice(id: 2, uid: "BuiltInMicrophoneDevice", name: "MacBook Microphone", hasInput: true)
    let external = InputDevice(id: 3, uid: "usb-mic", name: "USB mic", hasInput: true)
    var config: Configuration { try! Configuration(blockedInputUID: headset.uid, preferredInputUID: builtIn.uid) }

    func decide(_ current: InputDevice?, devices: [InputDevice]? = nil, pause: PauseState = PauseState(),
                now: Date = Date()) -> Decision {
        Policy.decide(configuration: config, pause: pause, now: now, current: current,
                      devices: devices ?? [headset, builtIn, external])
    }
    @Test func testReconnectRestoresPreferredMic() { #expect(decide(headset) == .restore(2)) }
    @Test func testManualOtherMicAndNoDefaultAreRespected() {
        #expect(decide(external) == .unchanged)
        #expect(decide(builtIn) == .unchanged)
        #expect(decide(nil) == .unchanged)
    }
    @Test func testRenameAndChangingRuntimeIDsDoNotBreakConfiguredUID() {
        let renamed = InputDevice(id: 44, uid: headset.uid, name: "Renamed headset", hasInput: true)
        let reconnected = InputDevice(id: 77, uid: builtIn.uid, name: builtIn.name, hasInput: true)
        #expect(decide(renamed, devices: [renamed, reconnected]) == .restore(77))
    }
    @Test func testSameNameDifferentUIDIsNotBlocked() {
        let other = InputDevice(id: 4, uid: "another-headset", name: headset.name, hasInput: true)
        #expect(decide(other) == .unchanged)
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
        #expect(throws: (any Error).self) { _ = try Configuration(blockedInputUID: "x", preferredInputUID: "x") }
        #expect(throws: (any Error).self) { _ = try Configuration(blockedInputUID: "", preferredInputUID: "y") }
        let bad = Data(#"{"version":2,"blockedInputUID":"x","preferredInputUID":"y"}"#.utf8)
        let decoded = try JSONDecoder().decode(Configuration.self, from: bad)
        #expect(throws: (any Error).self) { _ = try decoded.validate() }
    }
    @Test func testDiscoveryRequiresUnambiguousInputs() throws {
        #expect(try Configuration.discover(in: [headset, builtIn]) == config)
        #expect(throws: (any Error).self) { _ = try Configuration.discover(in: [builtIn]) }
        #expect(throws: (any Error).self) { _ = try Configuration.discover(in: [headset]) }
        #expect(throws: (any Error).self) { _ = try Configuration.discover(in: [headset, headset, builtIn]) }
    }
}
