import Foundation

/// Accessory battery levels reported by macOS. `system_profiler` omitted the
/// Zone Vibe 100 level, but `pmset -g accps` reports it on this Mac.
public enum AccessoryBattery {
    public static func parse(_ text: String) -> [String: Int] {
        var levels: [String: Int] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("-"), let percentIndex = line.firstIndex(of: "%") else { continue }
            let beforePercent = line[..<percentIndex]
            let parts = beforePercent.split(whereSeparator: \.isWhitespace)
            guard let digits = parts.last, let level = Int(digits), (0...100).contains(level) else { continue }
            var nameParts = Array(parts.dropLast())
            if nameParts.first?.hasPrefix("-") == true {
                nameParts[0] = nameParts[0].dropFirst()
            }
            if let last = nameParts.last, last.hasPrefix("(id=") {
                nameParts.removeLast()
            }
            let name = nameParts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !name.isEmpty && name != "InternalBattery-0" {
                levels[name] = level
            }
        }
        return levels
    }

    public static func level(for deviceName: String, in levels: [String: Int]) -> Int? {
        if let exact = levels[deviceName] { return exact }
        return levels.first(where: { deviceName.localizedCaseInsensitiveContains($0.key) || $0.key.localizedCaseInsensitiveContains(deviceName) })?.value
    }
}
