import AppKit
import CoreAudio
import Foundation
import StereoGuardCore

/// What Stereo Guard needs from the Mac's audio system. Tests use a fake.
public protocol AudioSystem {
    func snapshot() throws -> AudioSnapshot
    func defaultInputID() throws -> UInt32
    func setInput(_ id: UInt32) throws
    func setInputVolume(_ id: UInt32, _ volume: Float) throws
    /// Diagnosis only. Never consulted by enforcement.
    func inputClients(devices: [AudioDevice], runningApps: [RunningApp]) -> [MicrophoneClient]
}

public struct CoreAudioSystem: AudioSystem {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    public init() {}

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw GuardError("\(operation) failed (Core Audio OSStatus \(status)).") }
    }

    private func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var property = Self.address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0)
        }
        try check(status, "Read device string")
        guard let value else { throw GuardError("Core Audio returned an empty device string.") }
        return value.takeRetainedValue() as String
    }

    private func scalar(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> UInt32 {
        var property = Self.address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        try check(AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value), "Read audio property")
        return value
    }

    /// Device and process lists can grow between asking for the size and
    /// reading them, so a failed read is retried.
    private func objectIDs(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress) throws -> [AudioObjectID] {
        var property = property
        var status: OSStatus = noErr
        for _ in 0..<3 {
            var size: UInt32 = 0
            try check(AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size), "List audio objects")
            guard size > 0 else { return [] }
            var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
            status = ids.withUnsafeMutableBytes {
                AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0.baseAddress!)
            }
            if status == noErr { return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size)) }
        }
        try check(status, "Read audio object list")
        return []
    }

    private func float(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress) -> Float? {
        var property = property
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func sampleRate(_ id: AudioObjectID) -> Double {
        var property = Self.address(kAudioDevicePropertyNominalSampleRate)
        var value: Double = 0
        var size = UInt32(MemoryLayout<Double>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    private func channels(_ id: AudioObjectID, input: Bool) -> Int {
        var property = Self.address(kAudioDevicePropertyStreamConfiguration,
                                    input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: max(Int(size), MemoryLayout<AudioBufferList>.size),
                                                   alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, raw) == noErr else { return 0 }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private func device(_ id: AudioObjectID) -> AudioDevice? {
        let inputChannels = channels(id, input: true)
        let outputChannels = channels(id, input: false)
        guard let uid = try? string(id, kAudioDevicePropertyDeviceUID),
              let name = try? string(id, kAudioObjectPropertyName),
              let alive = try? scalar(id, kAudioDevicePropertyDeviceIsAlive) else { return nil }
        return AudioDevice(id: id, uid: uid, name: name,
                           hasInput: inputChannels > 0,
                           isAlive: alive != 0,
                           hasOutput: outputChannels > 0,
                           transport: (try? scalar(id, kAudioDevicePropertyTransportType)) ?? Transport.unknown,
                           sampleRate: sampleRate(id),
                           inputChannels: inputChannels,
                           outputChannels: outputChannels,
                           inputVolume: float(id, Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)))
    }

    public func snapshot() throws -> AudioSnapshot {
        // One disappearing Bluetooth device must not abort the whole check.
        let devices = try objectIDs(Self.system, Self.address(kAudioHardwarePropertyDevices)).compactMap(device)
        let inputID = try defaultInputID()
        let outputID = try scalar(Self.system, kAudioHardwarePropertyDefaultOutputDevice)
        if inputID != 0 && !devices.contains(where: { $0.id == inputID }) {
            throw GuardError("Current microphone could not be read.")
        }
        return AudioSnapshot(devices: devices, inputID: inputID, outputID: outputID)
    }

    public func defaultInputID() throws -> UInt32 { try scalar(Self.system, kAudioHardwarePropertyDefaultInputDevice) }

    public func setInput(_ id: UInt32) throws {
        var property = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        var value = id
        try check(AudioObjectSetPropertyData(Self.system, &property, 0, nil,
                                             UInt32(MemoryLayout<UInt32>.size), &value), "Set default microphone")
    }

    public func setInputVolume(_ id: UInt32, _ volume: Float) throws {
        var property = Self.address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput)
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(id, &property),
              AudioObjectIsPropertySettable(id, &property, &settable) == noErr,
              settable.boolValue else { return }
        var value = volume
        try check(AudioObjectSetPropertyData(id, &property, 0, nil,
                                             UInt32(MemoryLayout<Float32>.size), &value), "Set microphone volume")
    }

    /// Read-only list of processes with an active input stream. Available on
    /// macOS 14.2 and later. Older systems simply return an empty list.
    public func inputClients(devices: [AudioDevice], runningApps: [RunningApp]) -> [MicrophoneClient] {
        var property = Self.address(kAudioHardwarePropertyProcessObjectList)
        guard AudioObjectHasProperty(Self.system, &property),
              let processes = try? objectIDs(Self.system, property) else { return [] }
        let bluetooth = Set(devices.filter(\.isBluetooth).map(\.id))
        var clients: [MicrophoneClient] = []
        for process in processes where (try? scalar(process, kAudioProcessPropertyIsRunningInput)) == 1 {
            let pid = pid_t(bitPattern: (try? scalar(process, kAudioProcessPropertyPID)) ?? 0)
            if pid <= 0 || pid == ProcessInfo.processInfo.processIdentifier { continue }
            let used = try? objectIDs(process, Self.address(kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput))
            let usesHeadset = used.flatMap { $0.isEmpty ? nil : !bluetooth.isDisjoint(with: $0) }
            let running = NSRunningApplication(processIdentifier: pid)
            let bundleID = running?.bundleIdentifier ?? (try? string(process, kAudioProcessPropertyBundleID)).flatMap { $0.isEmpty ? nil : $0 }
            if let owner = bundleID.flatMap({ RunningApp.owner(ofBundleID: $0, in: runningApps) }) {
                clients.append(MicrophoneClient(name: owner.name, bundleID: owner.bundleID, usesHeadset: usesHeadset, isApp: true))
            } else {
                let name = running?.localizedName ?? bundleID ?? "Process \(pid)"
                clients.append(MicrophoneClient(name: name, bundleID: bundleID, usesHeadset: usesHeadset))
            }
        }
        // One app can own several processes. Keep one entry, preferring the headset user.
        var byName: [String: MicrophoneClient] = [:]
        for client in clients where byName[client.name]?.usesHeadset != true { byName[client.name] = client }
        return byName.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Calls back when the audio setup changes, and re-registers itself after the
/// Core Audio service restarts. Used by the helper and, read-only, by the menu.
/// All use must be on `queue`.
public final class AudioObserver {
    private struct Registration {
        let object: AudioObjectID
        let address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private let queue: DispatchQueue
    private let watchesOutputFormat: Bool
    private let onChange: () -> Void
    private var registrations: [Registration] = []
    /// Removal cannot be verified, so a callback from an older registration is ignored.
    private var generation = 0

    public init(queue: DispatchQueue, watchesOutputFormat: Bool, onChange: @escaping () -> Void) {
        self.queue = queue; self.watchesOutputFormat = watchesOutputFormat; self.onChange = onChange
    }

    /// Registers again from scratch. Returns false if any listener was refused.
    @discardableResult
    public func reset() -> Bool {
        dispatchPrecondition(condition: .onQueue(queue))
        generation += 1
        for item in registrations {
            var address = item.address
            _ = AudioObjectRemovePropertyListenerBlock(item.object, &address, queue, item.block)
        }
        registrations.removeAll()
        let system = CoreAudioSystem.system
        var complete = listen(system, kAudioHardwarePropertyServiceRestarted, resets: true)
        complete = listen(system, kAudioHardwarePropertyDefaultInputDevice) && complete
        complete = listen(system, kAudioHardwarePropertyDevices) && complete
        complete = listen(system, kAudioHardwarePropertyDefaultOutputDevice, resets: watchesOutputFormat) && complete
        if watchesOutputFormat {
            _ = listen(system, kAudioHardwarePropertyProcessObjectList)
            var address = CoreAudioSystem.address(kAudioHardwarePropertyDefaultOutputDevice)
            var output = AudioObjectID(0)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            if AudioObjectGetPropertyData(system, &address, 0, nil, &size, &output) == noErr, output != 0 {
                _ = listen(output, kAudioDevicePropertyNominalSampleRate)
                _ = listen(output, kAudioDevicePropertyStreamConfiguration, scope: kAudioDevicePropertyScopeOutput)
            }
        }
        return complete
    }

    private func listen(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, resets: Bool = false) -> Bool {
        var address = CoreAudioSystem.address(selector, scope)
        let current = generation
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.generation == current else { return }
            if resets {
                // Not from inside the callback: this removes the calling listener.
                self.queue.async {
                    guard self.generation == current else { return }
                    self.reset()
                    self.onChange()
                }
            } else {
                self.onChange()
            }
        }
        guard AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr else { return false }
        registrations.append(Registration(object: object, address: address, block: block))
        return true
    }
}
