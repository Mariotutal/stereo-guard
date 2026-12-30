import Foundation

/// Whether protection is really working. The menu bar shows this before it
/// shows playback quality, so a stopped helper can never look like "Stereo".
public enum ProtectionState: String, Codable, Equatable, Sendable {
    case notInstalled
    case stopped
    case needsUpdate
    case failing
    case waiting
    case paused
    case protecting

    public static func assess(installed: Bool, health: Health?, helperAlive: Bool, settingsReadable: Bool,
                              paused: Bool, now: Date) -> ProtectionState {
        guard installed else { return .notInstalled }
        guard let health, helperAlive else { return .stopped }
        guard health.helperVersion == ProductVersion.current else { return .needsUpdate }
        guard settingsReadable, now.timeIntervalSince(health.checkedAt) <= Health.staleAfter else { return .failing }
        if paused { return .paused }
        switch health.state {
        case "error": return .failing
        case "waiting": return .waiting
        default: return .protecting
        }
    }
}

public struct StatusInput: Codable, Equatable, Sendable {
    public var name: String
    public var uid: String
    public var bluetooth: Bool
    public var continuity: Bool
    public var current: Bool
    public var allowed: Bool
    public var available: Bool

    public init(name: String, uid: String, bluetooth: Bool, continuity: Bool, current: Bool, allowed: Bool,
                available: Bool = true) {
        self.name = name; self.uid = uid; self.bluetooth = bluetooth
        self.continuity = continuity; self.current = current; self.allowed = allowed
        self.available = available
    }
}

/// Everything a status report is made from. Gathering is the caller's job.
public struct StatusSources {
    public var installed = false
    public var helperLoaded = false
    public var helperAlive = false
    public var configuration: Configuration?
    public var pause = PauseState()
    public var health: Health?
    public var audio: AudioSnapshot?
    public var clients: [MicrophoneClient] = []
    public var batteries: [String: Int] = [:]
    public var bluetooth: [StatusBluetooth] = []
    public var knownDevices: [KnownDevice] = []
    public var lastAudioDevice: LastAudioDevice?
    public var runningApps: [RunningApp] = []
    public init() {}
}

/// The JSON keys from 0.7.0 are kept for scripts. New keys are only added.
public struct StatusReport: Encodable, Equatable, Sendable {
    public var product = "Stereo Guard"
    public var policy: String
    public var input: String
    public var output: String
    public var quality: PlaybackQuality
    public var qualityDetail: String
    public var clients: [String]
    public var health: String
    public var helper: String
    public var preferredUID: String
    public var fallbackUIDs: [String]
    public var allowedUIDs: [String]
    public var blockBluetooth: Bool
    public var blockContinuity: Bool
    public var lockInputVolume: Bool
    public var battery: String
    public var notifications: Bool
    public var inputs: [StatusInput]
    public var bluetoothDevices: [StatusBluetooth]
    public var outputFormat: String
    public var callCause: String
    public var callAdvice: String
    public var lingeringCall: Bool
    public var pauseUntilApp: String
    public var lastAudioDevice: String
    public var batteryPercent: Int
    // Added in 0.8.0.
    public var protection: ProtectionState
    public var helperVersion: String
    public var healthMessage: String
    public var blockedUIDs: [String]
    public var microphoneClients: [MicrophoneClient]
    public var inputIsBluetooth: Bool
    public var inputIsChosen: Bool
    public var outputIsBluetooth: Bool
    public var lastAudioDeviceConnected: Bool
    public var lastRestore: RestoreRecord?
    public var pausedUntil: Date?

    public init(_ sources: StatusSources, now: Date = Date()) {
        let configuration = sources.configuration
        let audio = sources.audio
        let input = audio?.input
        let output = audio?.output
        let paused = sources.pause.isPaused(at: now) { RunningApp.isRunning($0, in: sources.runningApps) }
        let quality = PlaybackQuality.assess(output: output)
        let live = (audio?.devices ?? []).filter(\.hasInput).map { device in
            StatusInput(name: device.name, uid: device.uid, bluetooth: device.isBluetooth,
                        continuity: device.isContinuity, current: device.id == audio?.inputID,
                        allowed: configuration?.allowedInputUIDs.contains(device.uid) ?? false)
        }
        let inputs = DeviceMemory.merge(live: live, remembered: sources.knownDevices, configuration: configuration)
        let preferredName = inputs.first { $0.uid == configuration?.preferredInputUID }?.name ?? "the preferred microphone"
        let diagnosis = CallDiagnosis.explain(
            quality: quality, input: input, preferredName: preferredName, clients: sources.clients,
            paused: paused, lastRestore: sources.health?.lastRestore?.at, now: now)
        let level = output.flatMap { AccessoryBattery.level(for: $0.name, in: sources.batteries) }
        let last = LastAudioDevice(output: output) ?? sources.lastAudioDevice

        policy = paused ? "paused" : "enabled"
        self.input = input?.name ?? "Unavailable"
        self.output = output?.name ?? "Unavailable"
        self.quality = quality
        qualityDetail = quality.label
        clients = Array(Set(sources.clients.map(\.name))).sorted()
        if let report = sources.health {
            let stale = now.timeIntervalSince(report.checkedAt) > Health.staleAfter
            health = "\(report.state) — \(report.message)\(stale ? " [stale status]" : "")"
        } else {
            health = "no health report available"
        }
        helper = sources.helperLoaded ? "loaded" : "not loaded"
        preferredUID = configuration?.preferredInputUID ?? ""
        fallbackUIDs = configuration?.fallbackInputUIDs ?? []
        allowedUIDs = configuration?.allowedInputUIDs ?? []
        blockBluetooth = configuration?.blockBluetoothInputs ?? true
        blockContinuity = configuration?.blockContinuityInputs ?? false
        lockInputVolume = configuration?.lockInputVolume ?? false
        battery = level.map { "\($0)%" } ?? ""
        notifications = configuration?.notificationsEnabled ?? true
        self.inputs = inputs
        bluetoothDevices = sources.bluetooth
        outputFormat = OutputFormat.label(sampleRate: output?.sampleRate ?? 0, channels: output?.outputChannels ?? 0)
        callCause = diagnosis.cause
        callAdvice = diagnosis.advice
        lingeringCall = diagnosis.lingering
        pauseUntilApp = paused ? sources.pause.untilApp ?? "" : ""
        lastAudioDevice = last?.name ?? ""
        batteryPercent = level ?? -1
        protection = ProtectionState.assess(
            installed: sources.installed, health: sources.health, helperAlive: sources.helperAlive,
            settingsReadable: configuration != nil, paused: paused, now: now)
        helperVersion = sources.health?.helperVersion ?? ""
        healthMessage = sources.health?.message ?? ""
        blockedUIDs = configuration?.blockedInputUIDs ?? []
        microphoneClients = sources.clients
        inputIsBluetooth = input?.isBluetooth ?? false
        inputIsChosen = input.map { configuration?.isChosen($0.uid) ?? false } ?? false
        outputIsBluetooth = output?.isBluetooth ?? false
        lastAudioDeviceConnected = last.map { saved in
            (audio?.devices ?? []).contains {
                $0.isBluetooth && $0.isAlive && ($0.uid == saved.uid || $0.name == saved.name)
            }
        } ?? false
        lastRestore = sources.health?.lastRestore
        pausedUntil = paused ? sources.pause.until : nil
    }

    /// The menu bar title.
    public var title: String {
        switch protection {
        case .notInstalled, .stopped: return "Off"
        case .needsUpdate: return "Update"
        case .failing, .waiting: return "Check"
        case .paused: return "Paused"
        case .protecting:
            switch quality {
            case .callMode: return "Call"
            case .stereo: return "Stereo"
            case .other, .unknown: return "Mic"
            }
        }
    }

    /// One sentence for the menu when protection is not simply working.
    public var protectionProblem: String? {
        switch protection {
        case .protecting, .paused, .notInstalled: return nil
        case .stopped: return "Protection is off because the helper is not running"
        case .needsUpdate:
            return ProductVersion.isOlder(helperVersion.isEmpty ? nil : helperVersion)
                ? "The helper is from an older version"
                : "The helper is from a newer version than this app"
        case .failing, .waiting: return healthMessage.isEmpty ? "The helper is not reporting" : healthMessage
        }
    }

    public var playbackSummary: String {
        outputFormat.isEmpty ? qualityDetail : "\(qualityDetail), \(outputFormat)"
    }

    /// The app to offer in "Pause until … quits": one on the headset
    /// microphone if known, and only one whose exit can be noticed.
    public var pausableClient: MicrophoneClient? {
        let apps = microphoneClients.filter(\.isApp)
        return apps.first { $0.usesHeadset == true } ?? apps.first
    }
}
