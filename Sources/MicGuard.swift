import Foundation
import CoreAudio

let system = AudioObjectID(kAudioObjectSystemObject)
func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
func stringProperty(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
    var property = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(device, &property, 0, nil, &size, $0)
    }
    guard status == noErr, let value else { return "" }
    return value.takeRetainedValue() as String
}
func devices() -> [AudioObjectID] {
    var property = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else { return [] }
    guard size > 0 else { return [] }
    var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    let status = result.withUnsafeMutableBytes { AudioObjectGetPropertyData(system, &property, 0, nil, &size, $0.baseAddress!) }
    return status == noErr ? result : []
}
func hasInput(_ device: AudioObjectID) -> Bool {
    var property = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
    var size: UInt32 = 0
    return AudioObjectGetPropertyDataSize(device, &property, 0, nil, &size) == noErr && size > 0
}
func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID {
    var property = address(selector)
    var value = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    _ = AudioObjectGetPropertyData(system, &property, 0, nil, &size, &value)
    return value
}
func setInput(_ device: AudioObjectID) -> OSStatus {
    var property = address(kAudioHardwarePropertyDefaultInputDevice)
    var value = device
    return AudioObjectSetPropertyData(system, &property, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
}
func name(_ device: AudioObjectID) -> String { stringProperty(device, kAudioObjectPropertyName) }
func log(_ message: String) { print("\(ISO8601DateFormatter().string(from: Date())) \(message)"); fflush(stdout) }

// Only replace the Zone Vibe input; intentional selections of other microphones are respected.
func enforce() {
    let current = defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
    guard name(current) == "Zone Vibe 100" else { return }
    guard let builtIn = devices().first(where: { hasInput($0) && stringProperty($0, kAudioDevicePropertyDeviceUID) == "BuiltInMicrophoneDevice" }) else {
        return // Never fall back to an arbitrary device.
    }
    let status = setInput(builtIn)
    log("Restore MacBook microphone: status=\(status)")
}

let args = CommandLine.arguments
if args.contains("--status") {
    for device in devices() {
        print("device=\(device) name=\(name(device)) input=\(hasInput(device)) uid=\(stringProperty(device, kAudioDevicePropertyDeviceUID))")
    }
    print("Default input: \(name(defaultDevice(kAudioHardwarePropertyDefaultInputDevice)))")
    print("Default output: \(name(defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)))")
} else if args.contains("--test-zone-input") {
    guard let zone = devices().first(where: { hasInput($0) && name($0) == "Zone Vibe 100" }) else { exit(2) }
    let status = setInput(zone)
    print("Test Zone input selection status=\(status)")
    exit(status == noErr ? 0 : 1)
} else if args.contains("--once") {
    enforce()
} else {
    let queue = DispatchQueue(label: "local.zonevibe.micguard")
    for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
        var property = address(selector)
        let status = AudioObjectAddPropertyListenerBlock(system, &property, queue) { _, _ in
            enforce()
            queue.asyncAfter(deadline: .now() + 1) { enforce() }
        }
        if status != noErr { log("Listener registration status=\(status)") }
    }
    // A low-frequency fallback covers audio-service restarts and wake/reconnect races.
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: 5, leeway: .milliseconds(500))
    timer.setEventHandler { enforce() }
    timer.resume()
    log("Started; restores only Zone Vibe input, never changes output or captures audio.")
    dispatchMain()
}
