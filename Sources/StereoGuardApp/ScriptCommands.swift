import Foundation
import StereoGuardCore

/// AppleScript waits for the helper and receives its error if it fails.
class StereoGuardScriptCommand: NSScriptCommand {
    var command: Command? { nil }

    override func performDefaultImplementation() -> Any? {
        suspendExecution()
        let command = self.command
        Task { @MainActor in
            var result: Any?
            do {
                if let command { try await CommandCenter.shared.run(command) }
                else { result = await StatusModel.shared.refreshed().playbackSummary }
            } catch {
                self.scriptErrorNumber = Int(errOSAGeneralError)
                self.scriptErrorString = error.localizedDescription
            }
            self.resumeExecution(withResult: result)
        }
        return nil
    }
}

@objc(StereoGuardPauseCommand) final class StereoGuardPauseCommand: StereoGuardScriptCommand {
    override var command: Command? { .pause(minutes: nil) }
}
@objc(StereoGuardResumeCommand) final class StereoGuardResumeCommand: StereoGuardScriptCommand {
    override var command: Command? { .resume }
}
@objc(StereoGuardHeadsetCommand) final class StereoGuardHeadsetCommand: StereoGuardScriptCommand {
    override var command: Command? { .useHeadset }
}
@objc(StereoGuardListeningCommand) final class StereoGuardListeningCommand: StereoGuardScriptCommand {
    override var command: Command? { .listening }
}
@objc(StereoGuardMeetingCommand) final class StereoGuardMeetingCommand: StereoGuardScriptCommand {
    override var command: Command? { .meeting }
}
@objc(StereoGuardReconnectCommand) final class StereoGuardReconnectCommand: StereoGuardScriptCommand {
    override var command: Command? { .reconnect }
}
/// No command: returns the playback summary.
@objc(StereoGuardPlaybackCommand) final class StereoGuardPlaybackCommand: StereoGuardScriptCommand {}
