import AppKit
import Darwin
import Foundation
import OSLog
import StereoGuardCore

/// Background enforcement. The menu bar app is a separate process, so closing
/// or crashing the menu cannot stop this helper. This class does the I/O;
/// `GuardEngine` makes the decisions.
public final class GuardRuntime {
    private let paths: InstallationPaths
    private let audio: AudioSystem
    private let runningApps: () -> [RunningApp]
    private let queue = DispatchQueue(label: "local.stereoguard.audio")
    private let logger = Logger(subsystem: InstallationPaths.label, category: "runtime")
    private var engine: GuardEngine
    private var observer: AudioObserver?
    private var tokens: [NSObjectProtocol] = []
    private var timer: DispatchSourceTimer?
    private var pendingCheck: DispatchWorkItem?
    private var lastHealth: Health?
    private var knownDevices: [KnownDevice]
    private var lastAudioDevice: LastAudioDevice?
    private var runLockFD: Int32 = -1

    public init(paths: InstallationPaths, audio: AudioSystem = CoreAudioSystem(),
                runningApps: @escaping () -> [RunningApp] = AppPresence.runningApps) {
        self.paths = paths; self.audio = audio; self.runningApps = runningApps
        let previous = try? Storage.read(Health.self, from: paths.health)
        engine = GuardEngine(restoreCount: previous?.restoreCount ?? 0, lastRestore: previous?.lastRestore)
        knownDevices = (try? Storage.read([KnownDevice].self, from: paths.knownDevices)) ?? []
        lastAudioDevice = try? Storage.read(LastAudioDevice.self, from: paths.lastAudioDevice)
    }

    public func start() {
        waitForExclusiveRunLock()
        tokens.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [weak self] _ in self?.queue.async { self?.listenAgain() } })
        tokens.append(StereoGuardNotification.observe(StereoGuardNotification.settingsChanged) { [weak self] in
            self?.queue.async { self?.engine.retryNow(); self?.scheduleCheck() }
        })
        queue.async { [self] in
            observer = AudioObserver(queue: queue, watchesOutputFormat: false) { [weak self] in self?.scheduleCheck() }
            listenAgain()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 5, leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in self?.check() }
            self.timer = timer
            timer.resume()
        }
    }

    private func listenAgain() {
        if observer?.reset() == false { logger.error("A listener was refused; the five-second fallback remains active.") }
        engine.retryNow()
        scheduleCheck()
    }

    private func scheduleCheck(after delay: DispatchTimeInterval = .milliseconds(100)) {
        pendingCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.check() }
        pendingCheck = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// One pass: read settings, decide, act, report. Internal so tests can drive it.
    func check(now: Date = Date()) {
        do {
            let configuration = try Storage.configuration(at: paths)
            let gate = engine.begin(pause: currentPause(now: now), now: now, isAppRunning: isAppRunning)
            if case .wait = gate { return }
            if case .paused(let message) = gate {
                if let snapshot = try? audio.snapshot() { remember(snapshot) }
                report("paused", message, now: now)
                return
            }
            let snapshot = try audio.snapshot()
            remember(snapshot)
            switch try engine.step(configuration: configuration, audio: snapshot, now: now) {
            case .idle(let state, let message):
                lockVolume(configuration, input: snapshot.input)
                report(state, message, now: now)
            case .restore(let device):
                try restore(device, seen: snapshot, now: now)
            }
        } catch {
            engine.failed(now: now)
            report("error", "\(error)", now: now)
        }
    }

    private func restore(_ device: AudioDevice, seen: AudioSnapshot, now: Date) throws {
        // A manual choice or a pause made since the snapshot wins.
        guard try audio.defaultInputID() == seen.inputID,
              !currentPause(now: now).isPaused(at: now, isAppRunning: isAppRunning) else {
            scheduleCheck()
            return
        }
        try audio.setInput(device.id)
        engine.restoreRequested(device, now: now)
        report("restoring", "Restoring \(device.name).", now: now)
        scheduleCheck(after: .milliseconds(400))
    }

    private func isAppRunning(_ name: String) -> Bool { RunningApp.isRunning(name, in: runningApps()) }

    /// A pause that waited for an app is over for good once the app quits, so
    /// reopening the app later does not pause protection again.
    private func currentPause(now: Date) -> PauseState {
        let pause = Storage.pause(at: paths)
        guard pause.paused, let app = pause.untilApp, !isAppRunning(app) else { return pause }
        do { try Storage.updatePause(at: paths) { $0 == pause ? PauseState() : $0 } }
        catch { logger.error("Could not clear the finished pause: \(String(describing: error), privacy: .public)") }
        return Storage.pause(at: paths)
    }

    /// Volume lock is optional. A volume error must not delay microphone restoration.
    private func lockVolume(_ configuration: Configuration, input: AudioDevice?) {
        guard let input, let volume = GuardEngine.volumeToSet(configuration: configuration, input: input) else { return }
        do { try audio.setInputVolume(input.id, volume) }
        catch { logger.error("Could not lock input volume: \(String(describing: error), privacy: .public)") }
    }

    /// Device memory is best effort and never affects enforcement.
    private func remember(_ snapshot: AudioSnapshot) {
        var changed = false
        let known = DeviceMemory.remember(live: snapshot.devices.filter(\.hasInput).map(KnownDevice.init), previous: knownDevices)
        if known != knownDevices, (try? Storage.write(known, to: paths.knownDevices)) != nil {
            knownDevices = known; changed = true
        }
        if let last = LastAudioDevice(output: snapshot.output), last != lastAudioDevice,
           (try? Storage.write(last, to: paths.lastAudioDevice)) != nil {
            lastAudioDevice = last; changed = true
        }
        if changed { StereoGuardNotification.post(StereoGuardNotification.stateChanged) }
    }

    private func report(_ state: String, _ message: String, now: Date) {
        let health = Health(state: state, message: message, restoreCount: engine.restoreCount,
                            lastRestore: engine.lastRestore, checkedAt: now)
        let changed = lastHealth.map {
            $0.state != state || $0.message != message || $0.restoreCount != health.restoreCount
        } ?? true
        guard changed || now.timeIntervalSince(lastHealth?.checkedAt ?? .distantPast) >= 30 else { return }
        if changed {
            if state == "error" { logger.error("\(message, privacy: .public)") }
            else { logger.notice("\(message, privacy: .public)") }
        }
        do {
            try Storage.write(health, to: paths.health)
            lastHealth = health
        } catch {
            logger.error("Could not write health status: \(String(describing: error), privacy: .public)")
        }
        if changed { StereoGuardNotification.post(StereoGuardNotification.stateChanged) }
    }

    /// launchd owns the helper, but a manual `micguard run` must not create a
    /// second enforcer. Waiting keeps KeepAlive from restarting a rejected copy.
    private func waitForExclusiveRunLock() {
        try? FileManager.default.createDirectory(at: paths.directory, withIntermediateDirectories: true)
        let descriptor = open(paths.runLock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return }
        flock(descriptor, LOCK_EX)
        runLockFD = descriptor
    }
}
