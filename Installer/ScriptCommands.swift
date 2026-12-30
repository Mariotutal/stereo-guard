import Foundation

@objc(StereoGuardPauseCommand)
final class StereoGuardPauseCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.performPause()
        return nil
    }
}

@objc(StereoGuardResumeCommand)
final class StereoGuardResumeCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.performResume()
        return nil
    }
}

@objc(StereoGuardHeadsetCommand)
final class StereoGuardHeadsetCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.performUseHeadset()
        return nil
    }
}

@objc(StereoGuardListeningCommand)
final class StereoGuardListeningCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.performListening()
        return nil
    }
}

@objc(StereoGuardMeetingCommand)
final class StereoGuardMeetingCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.performMeeting()
        return nil
    }
}

@objc(StereoGuardReconnectCommand)
final class StereoGuardReconnectCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.performReconnect()
        return nil
    }
}

@objc(StereoGuardPlaybackCommand)
final class StereoGuardPlaybackCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MenuDelegate.shared?.playbackSummary()
    }
}
