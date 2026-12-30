import Foundation

public struct PauseState: Codable, Equatable {
    public var paused: Bool
    public var until: Date?
    /// The name or bundle identifier of the app whose exit ends the pause.
    public var untilApp: String?

    public init(paused: Bool = false, until: Date? = nil, untilApp: String? = nil) {
        self.paused = paused; self.until = until; self.untilApp = untilApp
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        until = try container.decodeIfPresent(Date.self, forKey: .until)
        untilApp = try container.decodeIfPresent(String.self, forKey: .untilApp)
    }

    public func isPaused(at date: Date, isAppRunning: (String) -> Bool) -> Bool {
        guard paused else { return false }
        if let until, date >= until { return false }
        if let untilApp, !isAppRunning(untilApp) { return false }
        return true
    }
}

public enum Decision: Equatable {
    case unchanged
    case preferredUnavailable
    case restore(AudioDevice)
}

public enum Policy {
    /// Enforcement uses only the current input, the device list, and configured
    /// UIDs. Playback quality and the list of apps using a microphone are
    /// diagnosis and are deliberately not parameters here.
    public static func decide(configuration: Configuration, audio: AudioSnapshot) -> Decision {
        guard let current = audio.input, configuration.blocks(current) else { return .unchanged }
        for uid in [configuration.preferredInputUID] + configuration.fallbackInputUIDs {
            if let device = audio.devices.first(where: { $0.uid == uid && $0.hasInput && $0.isAlive }) {
                return .restore(device)
            }
        }
        return .preferredUnavailable
    }
}

public struct RestoreRecord: Codable, Equatable, Sendable {
    public var at: Date
    public var microphone: String
    public init(at: Date, microphone: String) { self.at = at; self.microphone = microphone }
}

/// The enforcement state machine: when to look, what to restore, how to verify
/// it, and how to back off. It performs no I/O, so the helper's behavior can be
/// tested without a headset.
public struct GuardEngine {
    public enum Gate: Equatable {
        case paused(message: String)
        case wait
        case proceed
    }

    public enum Step: Equatable {
        case idle(state: String, message: String)
        case restore(AudioDevice)
    }

    public private(set) var restoreCount: Int
    public private(set) var lastRestore: RestoreRecord?
    private var pending: (uid: String, name: String)?
    private var failures = 0
    private var nextAttempt = Date.distantPast

    public init(restoreCount: Int = 0, lastRestore: RestoreRecord? = nil) {
        self.restoreCount = restoreCount; self.lastRestore = lastRestore
    }

    /// Forget any backoff, because the user or the audio system changed something.
    public mutating func retryNow() { nextAttempt = .distantPast }

    public mutating func begin(pause: PauseState, now: Date, isAppRunning: (String) -> Bool) -> Gate {
        if pause.isPaused(at: now, isAppRunning: isAppRunning) {
            // Pausing also drops pending verification and retries.
            pending = nil; failures = 0; nextAttempt = .distantPast
            return .paused(message: pause.untilApp.map { "Automatic microphone restoration is paused until \($0) quits." }
                ?? "Automatic microphone restoration is paused.")
        }
        return now >= nextAttempt ? .proceed : .wait
    }

    public mutating func step(configuration: Configuration, audio: AudioSnapshot, now: Date) throws -> Step {
        if let expected = pending {
            pending = nil
            if audio.input?.uid == expected.uid {
                restoreCount += 1
                lastRestore = RestoreRecord(at: now, microphone: expected.name)
            } else if let current = audio.input, configuration.blocks(current) {
                throw GuardError("Microphone change did not stick; retrying with backoff.")
            }
        }
        switch Policy.decide(configuration: configuration, audio: audio) {
        case .unchanged:
            failures = 0; nextAttempt = .distantPast
            return .idle(state: "active", message: "Monitoring the Mac’s microphone.")
        case .preferredUnavailable:
            failures = 0
            return .idle(state: "waiting", message: "No preferred or fallback microphone is available; leaving input unchanged.")
        case .restore(let device):
            return .restore(device)
        }
    }

    public mutating func restoreRequested(_ device: AudioDevice, now: Date) {
        pending = (device.uid, device.name)
        nextAttempt = now.addingTimeInterval(0.3)
    }

    public mutating func failed(now: Date) {
        failures = min(failures + 1, 6)
        nextAttempt = now.addingTimeInterval(min(pow(2, Double(failures - 1)), 30))
    }

    /// The volume lock belongs to the preferred microphone only. A fallback has
    /// its own level and is left alone.
    public static func volumeToSet(configuration: Configuration, input: AudioDevice?) -> Float? {
        guard configuration.lockInputVolume, let locked = configuration.lockedInputVolume,
              let input, input.uid == configuration.preferredInputUID,
              let current = input.inputVolume, abs(current - locked) >= 0.01 else { return nil }
        return locked
    }
}
