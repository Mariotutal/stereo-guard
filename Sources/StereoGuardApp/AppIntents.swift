// Every action waits for the helper, so Shortcuts sees a failure as a failure.
import AppIntents
import Foundation
import StereoGuardCore

struct PauseProtectionIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Stereo Guard"
    static let description = IntentDescription("Pause microphone restoration.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        try await CommandCenter.shared.run(.pause(minutes: nil))
        return .result()
    }
}

struct ResumeProtectionIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Stereo Guard"
    static let description = IntentDescription("Resume microphone restoration.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        try await CommandCenter.shared.run(.resume)
        return .result()
    }
}

struct UseHeadsetIntent: AppIntent {
    static let title: LocalizedStringResource = "Use Headset Microphone"
    static let description = IntentDescription("Pause protection and select the headset microphone.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        try await CommandCenter.shared.run(.useHeadset)
        return .result()
    }
}

struct ListeningProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Listening Profile"
    static let description = IntentDescription("Turn Stereo Guard protection on.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        try await CommandCenter.shared.run(.listening)
        return .result()
    }
}

struct MeetingProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Meeting Profile"
    static let description = IntentDescription("Pause protection and select the headset microphone.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        try await CommandCenter.shared.run(.meeting)
        return .result()
    }
}

struct ReconnectHeadsetIntent: AppIntent {
    static let title: LocalizedStringResource = "Reconnect Headset"
    static let description = IntentDescription("Reconnect the last audio headset.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult {
        try await CommandCenter.shared.run(.reconnect)
        return .result()
    }
}

struct PlaybackStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Stereo Guard Playback"
    static let description = IntentDescription("Read whether Bluetooth playback is Stereo or Call.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: await StatusModel.shared.refreshed().playbackSummary)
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
