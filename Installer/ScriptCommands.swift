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
