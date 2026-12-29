import Foundation
import MicGuardCore

enum AccessoryBatteryReader {
    /// `pmset -g accps` is the public macOS listing that includes Zone Vibe 100.
    /// A hung or failed query returns no levels instead of blocking status.
    static func levels() -> [String: Int] {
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
