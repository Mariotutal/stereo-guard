import Foundation

// Everything in this file explains what is happening. None of it is an input to
// Policy or GuardEngine.

public enum PlaybackQuality: String, Codable, Equatable, Sendable {
    case stereo
    case callMode
    case other
    case unknown

    public var label: String {
        switch self {
        case .stereo: return "Stereo"
        case .callMode: return "Call mode"
        case .other: return "Standard"
        case .unknown: return "Unknown"
        }
    }

    /// Bluetooth output quality is judged from the output device, not the headset mic.
    /// A headset mic can stay at 16 kHz while playback is still stereo.
    public static func assess(output: AudioDevice?) -> PlaybackQuality {
        guard let output, output.isAlive, output.hasOutput || output.outputChannels > 0 else { return .unknown }
        guard output.isBluetooth else { return .other }
        if output.outputChannels > 0 && output.outputChannels < 2 { return .callMode }
        if output.sampleRate > 0 && output.sampleRate < 32000 { return .callMode }
        if output.outputChannels >= 2 && output.sampleRate >= 32000 { return .stereo }
        return .unknown
    }
}

public enum OutputFormat {
    public static func label(sampleRate: Double, channels: Int) -> String {
        guard sampleRate > 0 || channels > 0 else { return "" }
        let rate: String
        if sampleRate > 0 {
            let khz = sampleRate / 1000
            rate = khz == floor(khz) ? "\(Int(khz)) kHz" : String(format: "%.1f kHz", khz)
        } else {
            rate = "unknown rate"
        }
        let channelLabel = channels == 1 ? "1 channel" : "\(channels) channels"
        return "\(rate), \(channelLabel)"
    }
}

/// A process with an active input stream.
public struct MicrophoneClient: Codable, Equatable, Sendable {
    public var name: String
    public var bundleID: String?
    /// Whether it reads from a Bluetooth microphone. Nil when macOS does not say.
    public var usesHeadset: Bool?
    /// Whether "pause until it quits" can work: the name belongs to a running app.
    public var isApp: Bool

    public init(name: String, bundleID: String? = nil, usesHeadset: Bool? = nil, isApp: Bool = false) {
        self.name = name; self.bundleID = bundleID; self.usesHeadset = usesHeadset; self.isApp = isApp
    }
}

public struct RunningApp: Equatable {
    public var name: String
    public var bundleID: String?
    public init(name: String, bundleID: String?) { self.name = name; self.bundleID = bundleID }

    public static func isRunning(_ nameOrBundleID: String, in apps: [RunningApp]) -> Bool {
        !nameOrBundleID.isEmpty && apps.contains { $0.name == nameOrBundleID || $0.bundleID == nameOrBundleID }
    }

    /// Browsers and call apps often open the microphone from a helper process
    /// such as `com.example.app.helper`. Report the app the user can quit.
    public static func owner(ofBundleID bundleID: String, in apps: [RunningApp]) -> RunningApp? {
        apps.filter { app in
            guard let candidate = app.bundleID, !candidate.isEmpty else { return false }
            return bundleID == candidate || bundleID.hasPrefix(candidate + ".")
        }
        .min { ($0.bundleID?.count ?? 0) < ($1.bundleID?.count ?? 0) }
    }
}

public struct CallDiagnosis: Equatable {
    /// Bluetooth needs a moment to return to stereo after the microphone is
    /// restored. Before this has passed, Call mode is not yet a problem.
    public static let settleTime: TimeInterval = 5

    public var cause: String
    public var advice: String
    public var lingering: Bool

    public init(cause: String = "", advice: String = "", lingering: Bool = false) {
        self.cause = cause; self.advice = advice; self.lingering = lingering
    }

    public static func explain(quality: PlaybackQuality, input: AudioDevice?, preferredName: String,
                               clients: [MicrophoneClient], paused: Bool,
                               lastRestore: Date?, now: Date) -> CallDiagnosis {
        guard quality == .callMode else { return CallDiagnosis() }
        // Name only the apps on the headset microphone when macOS can tell.
        let onHeadset = clients.filter { $0.usesHeadset == true }
        let unknown = clients.filter { $0.usesHeadset == nil }
        let suspects = (onHeadset.isEmpty ? unknown : onHeadset).map(\.name)
        let names = suspects.joined(separator: ", ")

        if let input, !input.isBluetooth {
            if let lastRestore, now.timeIntervalSince(lastRestore) < settleTime {
                return CallDiagnosis(cause: "\(input.name) was just restored. Playback is returning to Stereo.")
            }
            guard !suspects.isEmpty else {
                return CallDiagnosis(
                    cause: "Call mode is on although \(input.name) is the Mac’s microphone.",
                    advice: "An app may have opened the headset microphone by name. Set that app to System Default or \(input.name).",
                    lingering: true)
            }
            return CallDiagnosis(
                cause: onHeadset.isEmpty ? "\(names) may be keeping Call mode on." : "\(names) is using the headset microphone.",
                advice: "Set the microphone in \(names) to System Default or \(input.name).",
                lingering: true)
        }
        let microphone = input?.name ?? "A headset microphone"
        let cause = suspects.isEmpty ? "\(microphone) is the Mac’s microphone." : "\(names) is using \(input?.name ?? "a microphone")."
        return CallDiagnosis(
            cause: cause,
            advice: paused ? "Resume protection when you want Stereo again."
                : "Choose \(preferredName) as the microphone to return to Stereo.",
            lingering: false)
    }
}
