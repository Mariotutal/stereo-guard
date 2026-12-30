import Foundation
import AppKit
import CoreAudio
import Darwin
import OSLog
import MicGuardCore

let settingsNotification = Notification.Name("local.stereoguard.settingsChanged")

/// Background enforcement. The menu bar app is a separate process, so closing
/// or crashing the menu cannot stop this helper.
final class GuardRuntime {
    private let paths: InstallationPaths
    private let queue = DispatchQueue(label: "local.stereoguard.audio")
    private let logger = Logger(subsystem: InstallationPaths.label, category: "runtime")
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var observers: [NSObjectProtocol] = []
    private var timer: DispatchSourceTimer?
    private var pending: DispatchWorkItem?
    private var lastMessage = ""
    private var lastHealthWrite = Date.distantPast
    private var nextAttempt = Date.distantPast
    private var failures = 0
    private var verificationUID: String?
    private var runLockFD: Int32 = -1

    init(paths: InstallationPaths) { self.paths = paths }

    func start() {
        waitForExclusiveRunLock()
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.queue.async { self?.resetListeners(); self?.scheduleCheck() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: settingsNotification, object: String(getuid()), queue: nil
        ) { [weak self] _ in
            self?.queue.async { self?.nextAttempt = .distantPast; self?.scheduleCheck() }
        })
        queue.async { [self] in
            resetListeners()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 5, leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in self?.check() }
            self.timer = timer
            timer.resume()
        }
    }

    private func resetListeners() {
        for (var property, callback) in listeners {
            _ = AudioObjectRemovePropertyListenerBlock(Audio.system, &property, queue, callback)
        }
        listeners.removeAll()
        for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice,
                         kAudioHardwarePropertyDevices, kAudioHardwarePropertyServiceRestarted] {
            var property = Audio.address(selector)
            let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                guard let self else { return }
                if selector == kAudioHardwarePropertyServiceRestarted {
                    // HAL invalidates listeners on reset; re-establish rather than keeping stale registrations.
                    self.queue.async { self.resetListeners(); self.scheduleCheck() }
                } else { self.scheduleCheck() }
            }
            let status = AudioObjectAddPropertyListenerBlock(Audio.system, &property, queue, callback)
            if status == noErr { listeners.append((property, callback)) }
            else { logger.error("Listener registration failed: \(status); five-second fallback remains active.") }
        }
        nextAttempt = .distantPast
    }

    private func scheduleCheck() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.check() }
        pending = work
        queue.asyncAfter(deadline: .now() + .milliseconds(100), execute: work)
    }

    private func report(_ state: String, _ message: String) {
        let key = "\(state): \(message)"
        if key != lastMessage {
            if state == "error" { logger.error("\(message, privacy: .public)") }
            else { logger.notice("\(message, privacy: .public)") }
        }
        if key != lastMessage || Date().timeIntervalSince(lastHealthWrite) >= 30 {
            do { try Storage.write(Health(state: state, message: message), to: paths.health) }
            catch { logger.error("Could not write health status: \(String(describing: error), privacy: .public)") }
            lastHealthWrite = Date()
        }
        lastMessage = key
    }

    private func check() {
        do {
            let configuration = try Storage.configuration(at: paths)
            var pause = try Storage.pause(at: paths)
            if pause.paused, let app = pause.untilApp, !AppPresence.isRunning(named: app) {
                pause = PauseState()
                try Storage.write(pause, to: paths.pause)
            }
            // Pausing also suppresses pending restore verification and retries.
            if pause.isPaused(at: Date(), untilAppRunning: pause.untilApp.map { AppPresence.isRunning(named: $0) } ?? true) {
                verificationUID = nil; failures = 0; nextAttempt = .distantPast
                let waiting = pause.untilApp.map { "Automatic microphone restoration is paused until \($0) quits." }
                    ?? "Automatic microphone restoration is paused."
                report("paused", waiting)
                return
            }
            guard Date() >= nextAttempt else { return }
            let audio = try Audio.snapshot()
            if let expected = verificationUID {
                verificationUID = nil
                if audio.input?.uid == expected {
                    report("active", "Preferred microphone restored and verified.")
                    // Keep this health message visible until the next check, so the
                    // menu can notice the restore instead of only the following idle state.
                    return
                } else if let current = audio.input, configuration.blocks(current) {
                    // Bluetooth-wide blocking often has no single blocked UID, so
                    // retry whenever the restored input is still a blocked device.
                    throw GuardError("Microphone change did not stick; retrying with backoff.")
                }
            }
            switch Policy.decide(configuration: configuration, pause: pause, now: Date(),
                                 current: audio.input, devices: audio.devices) {
            case .paused: break
            case .unchanged:
                failures = 0; nextAttempt = .distantPast
                // Volume lock is optional. A volume error must not delay microphone restoration.
                do { try lockVolumeIfNeeded(configuration: configuration, input: audio.input) }
                catch { logger.error("Could not lock input volume: \(String(describing: error), privacy: .public)") }
                let quality = PlaybackQuality.assess(output: audio.output)
                report("active", "Monitoring; playback is \(quality.label.lowercased()).")
            case .preferredUnavailable:
                failures = 0
                report("waiting", "Preferred microphone is unavailable; leaving input unchanged.")
            case .restore(let id):
                // Recheck immediately before writing, so an intervening manual input selection wins.
                let currentID = try Audio.scalar(Audio.system, kAudioHardwarePropertyDefaultInputDevice)
                guard currentID == audio.inputID else { scheduleCheck(); return }
                try Audio.setInput(id)
                verificationUID = audio.devices.first(where: { $0.id == id })?.uid ?? configuration.preferredInputUID
                nextAttempt = Date().addingTimeInterval(0.3)
                report("restoring", "Requested preferred microphone; awaiting Core Audio confirmation.")
                queue.asyncAfter(deadline: .now() + .milliseconds(400)) { [weak self] in self?.check() }
            }
        } catch {
            failures = min(failures + 1, 6)
            nextAttempt = Date().addingTimeInterval(min(pow(2, Double(failures - 1)), 30))
            report("error", "\(error)")
        }
    }

    /// launchd owns the helper, but a manual `micguard run` must not create a
    /// second enforcer. Waiting keeps KeepAlive from restarting a rejected copy.
    private func waitForExclusiveRunLock() {
        let path = paths.directory.appendingPathComponent("micguard.lock").path
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return }
        flock(fd, LOCK_EX)
        runLockFD = fd
    }

    /// Volume lock is optional and only applies to the microphone currently in use.
    /// Devices that do not expose a settable input volume are left alone.
    private func lockVolumeIfNeeded(configuration: Configuration, input: InputDevice?) throws {
        guard configuration.lockInputVolume, let volume = configuration.lockedInputVolume,
              let input, input.hasInput, !configuration.blocks(input) else { return }
        if let current = input.inputVolume, abs(current - volume) < 0.01 { return }
        try Audio.setInputVolume(AudioObjectID(input.id), volume)
    }
}
