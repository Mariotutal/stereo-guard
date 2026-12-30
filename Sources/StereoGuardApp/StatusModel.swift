import AppKit
import Foundation
import StereoGuardCore
import StereoGuardSystem

/// The app's view of the world. It observes Core Audio and the helper's files
/// read-only in this process, so no helper command is spawned to show status.
@MainActor
final class StatusModel {
    static let shared = StatusModel()

    private(set) var report = StatusReport(StatusSources())
    private(set) var isLoaded = false
    private(set) var bluetooth: [StatusBluetooth] = []
    private(set) var bluetoothProblem: String?

    private let worker = StatusWorker()
    private var reportObservers: [(StatusReport) -> Void] = []
    private var bluetoothObservers: [() -> Void] = []
    private var tokens: [NSObjectProtocol] = []
    private var fallback: Timer?
    private var refreshing = false
    private var refreshAgain = false
    private var readingBluetooth = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func onReport(_ body: @escaping (StatusReport) -> Void) { reportObservers.append(body) }
    func onBluetooth(_ body: @escaping () -> Void) { bluetoothObservers.append(body) }

    func start() {
        let refresh: () -> Void = { Task { @MainActor in StatusModel.shared.refresh() } }
        worker.observeAudio(refresh)
        tokens = [StereoGuardNotification.stateChanged, StereoGuardNotification.settingsChanged].map {
            StereoGuardNotification.observe($0, refresh)
        }
        tokens.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [worker] _ in worker.listenAgain(); refresh() })
        fallback = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in refresh() }
        fallback?.tolerance = 2
        self.refresh()
    }

    /// Coalesced: a request during a refresh causes exactly one more.
    func refresh() {
        guard !refreshing else { refreshAgain = true; return }
        refreshing = true
        let finishing = waiters
        waiters = []
        worker.compose { report in
            Task { @MainActor in
                self.report = report
                self.isLoaded = true
                self.refreshing = false
                self.reportObservers.forEach { $0(report) }
                finishing.forEach { $0.resume() }
                if self.refreshAgain { self.refreshAgain = false; self.refresh() }
            }
        }
    }

    /// Returns after a refresh that started no earlier than this call.
    func refreshed() async -> StatusReport {
        await withCheckedContinuation { waiters.append($0); refresh() }
        return report
    }

    func refresh(at date: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, date.timeIntervalSinceNow + 0.05)) {
            Task { @MainActor in self.refresh() }
        }
    }

    /// The paired-device list is slow to read and rarely changes, so it is read
    /// only when the menu or Settings is about to show it.
    func refreshBluetooth() {
        guard !readingBluetooth else { return }
        readingBluetooth = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try BluetoothRadio.devices().map(\.status) }
            Task { @MainActor in
                self.readingBluetooth = false
                switch result {
                case .success(let devices): self.bluetooth = devices; self.bluetoothProblem = nil
                case .failure(let error): self.bluetoothProblem = error.localizedDescription
                }
                self.bluetoothObservers.forEach { $0() }
            }
        }
    }
}

/// Everything here runs on one background queue.
private final class StatusWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.stereoguard.menu.status", qos: .utility)
    private let composer = StatusComposer(paths: InstallationPaths())
    private var observer: AudioObserver?
    private var pending: DispatchWorkItem?
    private var batteries: [String: Int] = [:]
    private var batteriesReadAt = Date.distantPast
    private var batteryOutput = ""

    func observeAudio(_ onChange: @escaping () -> Void) {
        queue.async { [self] in
            observer = AudioObserver(queue: queue, watchesOutputFormat: true) { [weak self] in
                guard let self else { return }
                // One Bluetooth change arrives as a burst of callbacks.
                self.pending?.cancel()
                let work = DispatchWorkItem(block: onChange)
                self.pending = work
                self.queue.asyncAfter(deadline: .now() + .milliseconds(150), execute: work)
            }
            observer?.reset()
        }
    }

    func listenAgain() { queue.async { [self] in observer?.reset() } }

    func compose(_ completion: @escaping (StatusReport) -> Void) {
        queue.async { [self] in
            var report = composer.compose(batteries: batteries)
            if report.outputIsBluetooth, report.output != batteryOutput || Date().timeIntervalSince(batteriesReadAt) > 180 {
                batteries = AccessoryBatteryReader.levels()
                batteriesReadAt = Date()
                batteryOutput = report.output
                report = composer.compose(batteries: batteries)
            }
            completion(report)
        }
    }
}
