import AppKit
import StereoGuardCore

public enum AppPresence {
    public static func runningApps() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, app.activationPolicy != .prohibited, let name = app.localizedName, !name.isEmpty else { return nil }
            return RunningApp(name: name, bundleID: app.bundleIdentifier)
        }
    }
}
