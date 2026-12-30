import Foundation

public struct GuardError: Error, CustomStringConvertible, LocalizedError, Equatable {
    public let description: String
    public init(_ description: String) { self.description = description }
    public var errorDescription: String? { description }
}

/// The version compiled into both the helper and the menu app. `build.sh`
/// refuses to build when this differs from the VERSION file.
public enum ProductVersion {
    public static let current = "0.8.0"

    /// True when `installed` is older than `other`. A helper that reports no
    /// version is 0.7.0 or earlier, so it is always older.
    public static func isOlder(_ installed: String?, than other: String = current) -> Bool {
        guard let installed else { return true }
        return installed.compare(other, options: .numeric) == .orderedAscending
    }
}
