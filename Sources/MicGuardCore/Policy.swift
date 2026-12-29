import Foundation

public struct InputDevice: Equatable {
    public let id: UInt32
    public let uid: String
    public let name: String
    public let hasInput: Bool
    public let isAlive: Bool

    public init(id: UInt32, uid: String, name: String, hasInput: Bool, isAlive: Bool = true) {
        self.id = id; self.uid = uid; self.name = name
        self.hasInput = hasInput; self.isAlive = isAlive
    }
}

public struct Configuration: Codable, Equatable {
    public var version: Int = 1
    public let blockedInputUID: String
    public let preferredInputUID: String

    public init(blockedInputUID: String, preferredInputUID: String) throws {
        self.blockedInputUID = blockedInputUID
        self.preferredInputUID = preferredInputUID
        try validate()
    }

    public func validate() throws {
        guard version == 1, !blockedInputUID.isEmpty, !preferredInputUID.isEmpty,
              blockedInputUID != preferredInputUID else {
            throw GuardError("Invalid configuration: use two different, nonempty input UIDs (version 1).")
        }
    }

    public static func discover(in devices: [InputDevice]) throws -> Configuration {
        let blocked = devices.filter { $0.hasInput && $0.isAlive && $0.name == "Zone Vibe 100" }
        guard blocked.count == 1 else {
            throw GuardError("Connect one Zone Vibe 100, or configure device UIDs explicitly with 'configure'.")
        }
        let preferred = devices.filter { $0.hasInput && $0.isAlive && $0.uid == "BuiltInMicrophoneDevice" }
        guard preferred.count == 1 else {
            throw GuardError("No unique built-in microphone found. Use 'devices' and 'configure' to choose one.")
        }
        return try Configuration(blockedInputUID: blocked[0].uid, preferredInputUID: preferred[0].uid)
    }
}

public struct PauseState: Codable, Equatable {
    public var paused: Bool
    public var until: Date?
    public init(paused: Bool = false, until: Date? = nil) { self.paused = paused; self.until = until }
    public func isPaused(at date: Date) -> Bool { paused && (until.map { date < $0 } ?? true) }
}

public enum Decision: Equatable {
    case paused
    case unchanged
    case preferredUnavailable
    case restore(UInt32)
}

public enum Policy {
    public static func decide(configuration: Configuration, pause: PauseState, now: Date,
                              current: InputDevice?, devices: [InputDevice]) -> Decision {
        if pause.isPaused(at: now) { return .paused }
        guard current?.uid == configuration.blockedInputUID else { return .unchanged }
        guard let preferred = devices.first(where: {
            $0.uid == configuration.preferredInputUID && $0.hasInput && $0.isAlive
        }) else { return .preferredUnavailable }
        return .restore(preferred.id)
    }
}

public struct GuardError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}
