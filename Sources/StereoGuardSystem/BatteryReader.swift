import Foundation
import StereoGuardCore

public enum AccessoryBatteryReader {
    /// `pmset -g accps` is the public macOS listing that includes Zone Vibe 100.
    /// A hung or failed query returns no levels instead of blocking status.
    public static func levels() -> [String: Int] {
        guard let result = try? Subprocess.run("/usr/bin/pmset", ["-g", "accps"], timeout: 2), result.status == 0 else { return [:] }
        return AccessoryBattery.parse(result.outputText)
    }
}
