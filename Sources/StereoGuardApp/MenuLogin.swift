import Foundation
import StereoGuardCore

/// The optional login item that opens this app. Protection does not depend on
/// it. launchd reads the file at the next login, so nothing is started here.
enum MenuLogin {
    static func apply(_ enabled: Bool) throws {
        let paths = InstallationPaths()
        let fm = FileManager.default
        guard enabled else {
            if fm.fileExists(atPath: paths.menuAgent.path) { try fm.removeItem(at: paths.menuAgent) }
            return
        }
        // A copy run from elsewhere, such as dist/, must not register itself.
        guard fm.fileExists(atPath: paths.menuApp.path) else { return }
        let properties: [String: Any] = [
            "Label": InstallationPaths.menuLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", paths.menuApp.path],
            "RunAtLoad": true, "KeepAlive": false,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
        if (try? Data(contentsOf: paths.menuAgent)) == data { return }
        try fm.createDirectory(at: paths.menuAgent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: paths.menuAgent, options: .atomic)
    }
}
