import Foundation

public enum Notice: Equatable, Sendable {
    case droppedToCall(cause: String, advice: String)
    case lingeringCall(cause: String, advice: String)
    case restored(microphone: String)
    case lowBattery(device: String, percent: Int)
    case protectionStopped

    public var title: String {
        switch self {
        case .droppedToCall: return "Playback dropped to Call"
        case .lingeringCall: return "Call mode is still on"
        case .restored: return "Microphone restored"
        case .lowBattery: return "Headset battery is low"
        case .protectionStopped: return "Stereo Guard is not protecting"
        }
    }

    public var body: String {
        switch self {
        case .droppedToCall(let cause, let advice), .lingeringCall(let cause, let advice):
            return [cause, advice].filter { !$0.isEmpty }.joined(separator: " ")
        case .restored(let microphone): return "\(microphone) is the Mac’s microphone again."
        case .lowBattery(let device, let percent): return "\(device) is at \(percent)%."
        case .protectionStopped: return "The helper stopped. Choose Start Helper in the menu."
        }
    }

    public var offersCallActions: Bool {
        switch self {
        case .droppedToCall, .lingeringCall: return true
        default: return false
        }
    }
}

/// Turns a sequence of status reports into notices. Conditions that need time
/// are measured here, so the result does not depend on how often status is read.
public struct NoticeTracker {
    public static let dropDelay: TimeInterval = 2
    public static let stoppedDelay: TimeInterval = 10
    static let lowBattery = 20
    static let batteryRearm = 25

    private var started = false
    private var lastRestoreAt: Date?
    private var callSince: Date?
    private var safeInputSince: Date?
    private var announcedCall = false
    private var warnedBatteries: Set<String> = []
    private var wasRunning = false
    private var stoppedSince: Date?

    /// When to look again even if nothing changes, so a pending notice is not late.
    public private(set) var nextCheck: Date?

    public init() {}

    public mutating func observe(_ report: StatusReport, now: Date) -> [Notice] {
        var notices: [Notice] = []
        nextCheck = nil

        if let restore = report.lastRestore {
            if started, restore.at > (lastRestoreAt ?? .distantPast) {
                notices.append(.restored(microphone: restore.microphone))
            }
            lastRestoreAt = max(restore.at, lastRestoreAt ?? .distantPast)
        }
        observeCall(report, now: now, notices: &notices)
        observeBattery(report, notices: &notices)
        observeHelper(report, now: now, notices: &notices)
        started = true
        return report.notifications ? notices : []
    }

    private mutating func observeCall(_ report: StatusReport, now: Date, notices: inout [Notice]) {
        // While paused, or on a microphone the user chose, Call mode is expected.
        guard report.quality == .callMode, report.protection == .protecting else {
            callSince = nil; safeInputSince = nil; announcedCall = false
            return
        }
        guard !(report.inputIsBluetooth && report.inputIsChosen) else { return }
        let start = callSince ?? now
        callSince = start
        safeInputSince = report.inputIsBluetooth ? nil : safeInputSince ?? now
        guard !announcedCall else { return }

        let due: Date
        if let safe = safeInputSince {
            due = max(safe, lastRestoreAt ?? .distantPast).addingTimeInterval(CallDiagnosis.settleTime)
        } else {
            due = start.addingTimeInterval(Self.dropDelay)
        }
        guard now >= due else { schedule(due); return }
        announcedCall = true
        notices.append(safeInputSince != nil
            ? .lingeringCall(cause: report.callCause, advice: report.callAdvice)
            : .droppedToCall(cause: report.callCause, advice: report.callAdvice))
    }

    private mutating func observeBattery(_ report: StatusReport, notices: inout [Notice]) {
        guard report.batteryPercent >= 0 else { return }
        if report.batteryPercent > Self.batteryRearm { warnedBatteries.remove(report.output) }
        if report.batteryPercent <= Self.lowBattery, warnedBatteries.insert(report.output).inserted {
            notices.append(.lowBattery(device: report.output, percent: report.batteryPercent))
        }
    }

    private mutating func observeHelper(_ report: StatusReport, now: Date, notices: inout [Notice]) {
        guard report.protection == .stopped else {
            stoppedSince = nil
            wasRunning = report.protection != .notInstalled
            return
        }
        guard wasRunning else { return }
        let start = stoppedSince ?? now
        stoppedSince = start
        let due = start.addingTimeInterval(Self.stoppedDelay)
        guard now >= due else { schedule(due); return }
        wasRunning = false
        notices.append(.protectionStopped)
    }

    private mutating func schedule(_ date: Date) { nextCheck = min(nextCheck ?? date, date) }
}
