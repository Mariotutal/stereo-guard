import Foundation
import MicGuardCore

enum AccessoryBatteryReader {
    private static let cacheURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("stereoguard-battery.json")
    private struct Cache: Codable {
        var savedAt: Date
        var levels: [String: Int]
    }

    /// `pmset -g accps` is the public macOS listing that includes Zone Vibe 100.
    /// A hung or failed query returns no levels instead of blocking status.
    /// Results are cached briefly so the menu's two-second poll does not spawn
    /// `pmset` on every refresh.
    static func levels() -> [String: Int] {
        if let cached = cachedLevels(), Date().timeIntervalSince(cached.savedAt) < 20 {
            return cached.levels
        }
        let fresh = readPmset()
        if let data = try? JSONEncoder().encode(Cache(savedAt: Date(), levels: fresh)) {
            try? data.write(to: cacheURL, options: .atomic)
        }
        return fresh
    }

    private static func cachedLevels() -> Cache? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(Cache.self, from: data)
    }

    private static func readPmset() -> [String: Int] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "accps"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return [:] }
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            return [:]
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return AccessoryBattery.parse(String(decoding: data, as: UTF8.self))
    }
}
