import Foundation

enum MenuLogin {
    static var agent: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/local.stereoguard.menu.plist")
    }

    static var app: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Stereo Guard.app")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: agent.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        let fm = FileManager.default
        if enabled {
            guard fm.fileExists(atPath: app.path) else {
                throw NSError(domain: "StereoGuard", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "Stereo Guard.app is not in the home Applications folder."])
            }
            let properties: [String: Any] = [
                "Label": "local.stereoguard.menu",
                "ProgramArguments": ["/usr/bin/open", "-a", app.path],
                "RunAtLoad": true, "KeepAlive": false,
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
            try fm.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: agent, options: .atomic)
            launchctl(["bootout", "gui/\(getuid())/local.stereoguard.menu"])
            launchctl(["bootstrap", "gui/\(getuid())", agent.path])
        } else {
            launchctl(["bootout", "gui/\(getuid())/local.stereoguard.menu"])
            if fm.fileExists(atPath: agent.path) { try fm.removeItem(at: agent) }
        }
    }

    private static func launchctl(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
    }
}
