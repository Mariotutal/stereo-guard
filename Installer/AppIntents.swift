import AppIntents
import Foundation

struct PauseProtectionIntent: AppIntent {
    static var title: LocalizedStringResource = "Pause Stereo Guard"
    static var description = IntentDescription("Pause microphone restoration.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { MenuDelegate.shared?.performPause() }
        return .result()
    }
}

struct ResumeProtectionIntent: AppIntent {
    static var title: LocalizedStringResource = "Resume Stereo Guard"
    static var description = IntentDescription("Resume microphone restoration.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { MenuDelegate.shared?.performResume() }
        return .result()
    }
}

struct UseHeadsetIntent: AppIntent {
    static var title: LocalizedStringResource = "Use Headset Microphone"
    static var description = IntentDescription("Pause protection and select the headset microphone.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { MenuDelegate.shared?.performUseHeadset() }
        return .result()
    }
}

struct ListeningProfileIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Listening Profile"
    static var description = IntentDescription("Turn Stereo Guard protection on.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { MenuDelegate.shared?.performListening() }
        return .result()
    }
}

struct MeetingProfileIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Meeting Profile"
    static var description = IntentDescription("Pause protection and select the headset microphone.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { MenuDelegate.shared?.performMeeting() }
        return .result()
    }
}

struct ReconnectHeadsetIntent: AppIntent {
    static var title: LocalizedStringResource = "Reconnect Headset"
    static var description = IntentDescription("Reconnect the last audio headset.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { MenuDelegate.shared?.performReconnect() }
        return .result()
    }
}

struct PlaybackStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Stereo Guard Playback"
    static var description = IntentDescription("Read whether Bluetooth playback is Stereo or Call.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let summary = await MainActor.run { MenuDelegate.shared?.playbackSummary() ?? "Unknown" }
        return .result(value: summary)
    }
}

struct StereoGuardShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PauseProtectionIntent(), phrases: ["Pause \(.applicationName)"])
        AppShortcut(intent: ResumeProtectionIntent(), phrases: ["Resume \(.applicationName)"])
        AppShortcut(intent: UseHeadsetIntent(), phrases: ["Use the headset microphone with \(.applicationName)"])
        AppShortcut(intent: ListeningProfileIntent(), phrases: ["Start listening with \(.applicationName)"])
        AppShortcut(intent: MeetingProfileIntent(), phrases: ["Start a meeting with \(.applicationName)"])
        AppShortcut(intent: ReconnectHeadsetIntent(), phrases: ["Reconnect the headset with \(.applicationName)"])
        AppShortcut(intent: PlaybackStatusIntent(), phrases: ["Get playback from \(.applicationName)"])
    }
}
