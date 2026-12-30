import AppKit
import Foundation

enum AppPresence {
    static func isRunning(named name: String) -> Bool {
        guard !name.isEmpty else { return false }
        return NSWorkspace.shared.runningApplications.contains {
            $0.localizedName == name || $0.bundleIdentifier == name
        }
    }
}
