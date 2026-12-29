import Foundation
import CoreAudio
import MicGuardCore

struct AudioSnapshot {
    let devices: [InputDevice]
    let inputID: UInt32
    let outputID: UInt32
    var input: InputDevice? { devices.first { $0.id == inputID } }
    var output: InputDevice? { devices.first { $0.id == outputID } }
}

enum Audio {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else {
            throw GuardError("\(operation) failed (Core Audio OSStatus \(status)).")
        }
    }
    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var property = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0)
        }
        try check(status, "Read device string")
        guard let value else { throw GuardError("Core Audio returned an empty device string.") }
        return value.takeRetainedValue() as String
    }
    static func scalar(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> UInt32 {
        var property = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        try check(AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value), "Read audio property")
        return value
    }
    static func deviceIDs() throws -> [AudioObjectID] {
        var property = address(kAudioHardwarePropertyDevices)
        // Devices can appear between the size query and the read.
        for attempt in 0..<3 {
            var size: UInt32 = 0
            try check(AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size), "List audio devices")
            guard size > 0 else { return [] }
            var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
            let status = ids.withUnsafeMutableBytes {
                AudioObjectGetPropertyData(system, &property, 0, nil, &size, $0.baseAddress!)
            }
            if status == noErr { return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size)) }
            if attempt == 2 { try check(status, "Read audio device list") }
        }
        return []
    }
    static func snapshot() throws -> AudioSnapshot {
        let devices = try deviceIDs().map { id -> InputDevice in
            var property = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
            var size: UInt32 = 0
            try check(AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size), "Read input streams")
            return try InputDevice(id: id, uid: string(id, kAudioDevicePropertyDeviceUID),
                                   name: string(id, kAudioObjectPropertyName), hasInput: size > 0,
                                   isAlive: scalar(id, kAudioDevicePropertyDeviceIsAlive) != 0)
        }
        return try AudioSnapshot(devices: devices,
                                 inputID: scalar(system, kAudioHardwarePropertyDefaultInputDevice),
                                 outputID: scalar(system, kAudioHardwarePropertyDefaultOutputDevice))
    }
    static func setInput(_ id: UInt32) throws {
        var property = address(kAudioHardwarePropertyDefaultInputDevice)
        var value = id
        try check(AudioObjectSetPropertyData(system, &property, 0, nil,
                                            UInt32(MemoryLayout<UInt32>.size), &value), "Set default microphone")
    }
}
