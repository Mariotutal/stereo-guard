import Foundation
import CoreAudio
import AppKit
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
    static func inputVolume(_ id: AudioObjectID) -> Float? {
        var property = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }
    static func setInputVolume(_ id: AudioObjectID, _ volume: Float) throws {
        var property = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(id, &property),
              AudioObjectIsPropertySettable(id, &property, &settable) == noErr,
              settable.boolValue else { return }
        var value = volume
        try check(AudioObjectSetPropertyData(id, &property, 0, nil,
                                            UInt32(MemoryLayout<Float32>.size), &value), "Set microphone volume")
    }
    static func sampleRate(_ id: AudioObjectID) -> Double {
        var property = address(kAudioDevicePropertyNominalSampleRate)
        var value: Double = 0
        var size = UInt32(MemoryLayout<Double>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }
    static func channels(_ id: AudioObjectID, input: Bool) -> Int {
        var property = address(kAudioDevicePropertyStreamConfiguration,
                               input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, raw) == noErr else { return 0 }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) { $0 + Int($1.mNumberChannels) }
    }
    static func deviceIDs() throws -> [AudioObjectID] {
        var property = address(kAudioHardwarePropertyDevices)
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
    static func device(id: AudioObjectID) -> InputDevice? {
        let inputChannels = channels(id, input: true)
        let outputChannels = channels(id, input: false)
        guard let uid = try? string(id, kAudioDevicePropertyDeviceUID),
              let name = try? string(id, kAudioObjectPropertyName),
              let alive = try? scalar(id, kAudioDevicePropertyDeviceIsAlive) else { return nil }
        return InputDevice(id: id, uid: uid, name: name,
                           hasInput: inputChannels > 0,
                           isAlive: alive != 0,
                           hasOutput: outputChannels > 0,
                           transport: (try? scalar(id, kAudioDevicePropertyTransportType)) ?? Transport.unknown,
                           sampleRate: sampleRate(id),
                           inputChannels: inputChannels,
                           outputChannels: outputChannels,
                           inputVolume: inputVolume(id))
    }
    static func snapshot() throws -> AudioSnapshot {
        // One disappearing Bluetooth device must not abort the whole check.
        let devices = try deviceIDs().compactMap(device(id:))
        let inputID = try scalar(system, kAudioHardwarePropertyDefaultInputDevice)
        let outputID = try scalar(system, kAudioHardwarePropertyDefaultOutputDevice)
        if inputID != 0 && !devices.contains(where: { $0.id == inputID }) {
            throw GuardError("Current microphone could not be read.")
        }
        return AudioSnapshot(devices: devices, inputID: inputID, outputID: outputID)
    }
    static func setInput(_ id: UInt32) throws {
        var property = address(kAudioHardwarePropertyDefaultInputDevice)
        var value = id
        try check(AudioObjectSetPropertyData(system, &property, 0, nil,
                                            UInt32(MemoryLayout<UInt32>.size), &value), "Set default microphone")
    }

    /// Read-only list of processes with an active input stream. Available on
    /// macOS 14.2 and later. Older systems simply return an empty list.
    /// This never records audio and is not used for enforcement.
    static func inputClients() -> [String] {
        var property = address(kAudioHardwarePropertyProcessObjectList)
        guard AudioObjectHasProperty(system, &property) else { return [] }
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &ids) == noErr else { return [] }
        var names: [String] = []
        for id in ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size) {
            guard (try? scalar(id, kAudioProcessPropertyIsRunningInput)) == 1 else { continue }
            let pid = pid_t((try? scalar(id, kAudioProcessPropertyPID)) ?? 0)
            if pid == ProcessInfo.processInfo.processIdentifier { continue }
            if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName, !name.isEmpty {
                names.append(name)
            } else if let bundle = try? string(id, kAudioProcessPropertyBundleID), !bundle.isEmpty {
                names.append(bundle)
            } else if pid > 0 {
                names.append("pid \(pid)")
            }
        }
        return Array(Set(names)).sorted()
    }
}
