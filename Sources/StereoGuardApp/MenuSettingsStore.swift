import Foundation
import StereoGuardCore

/// Reads and writes menu-settings.json. Only this app writes that file.
enum MenuSettingsStore {
    static func load() -> MenuSettings {
        (try? Storage.read(MenuSettings.self, from: InstallationPaths().menuSettings)) ?? MenuSettings()
    }

    static func update(_ change: (inout MenuSettings) -> Void) throws {
        var settings = load()
        change(&settings)
        try Storage.write(settings, to: InstallationPaths().menuSettings)
    }
}
