import Foundation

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

public struct CallDiagnosis: Equatable {
    public var cause: String
    public var advice: String
    public var lingering: Bool

    public init(cause: String, advice: String, lingering: Bool) {
        self.cause = cause; self.advice = advice; self.lingering = lingering
    }

    /// Explain Call mode from the current microphone, preferred microphone, and
    /// apps that currently have an input stream. This is diagnosis only.
    public static func explain(quality: PlaybackQuality, inputName: String, preferredName: String,
                               clients: [String], inputIsPreferred: Bool) -> CallDiagnosis {
        guard quality == .callMode else {
            return CallDiagnosis(cause: "", advice: "", lingering: false)
        }
        let apps = clients.filter { !$0.isEmpty }
        let appList = apps.joined(separator: ", ")
        if inputIsPreferred {
            let cause = apps.isEmpty
                ? "Call mode is still on after \(preferredName) was restored."
                : "\(appList) kept Call mode on after \(preferredName) was restored."
            let advice = apps.isEmpty
                ? "An app may have opened the headset microphone by name. Set that app to System Default or \(preferredName)."
                : "Set \(appList) to System Default or \(preferredName)."
            return CallDiagnosis(cause: cause, advice: advice, lingering: true)
        }
        if !apps.isEmpty {
            return CallDiagnosis(
                cause: "\(appList) \(apps.count == 1 ? "is" : "are") using a microphone.",
                advice: "Set \(appList) to System Default or \(preferredName).",
                lingering: false
            )
        }
        if !inputName.isEmpty && inputName != "Unavailable" {
            return CallDiagnosis(
                cause: "\(inputName) is the Mac’s microphone.",
                advice: "Restore \(preferredName), or set the call app to System Default.",
                lingering: false
            )
        }
        return CallDiagnosis(
            cause: "Bluetooth playback is in Call mode.",
            advice: "Keep the preferred microphone selected, and set call apps to System Default.",
            lingering: false
        )
    }
}

public struct LastAudioDevice: Codable, Equatable {
    public var name: String
    public init(name: String) { self.name = name }
}
