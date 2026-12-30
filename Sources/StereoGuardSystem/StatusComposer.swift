import Foundation
import StereoGuardCore

public enum StereoGuardNotification {
    /// Commands post this after changing settings.
    public static let settingsChanged = Notification.Name("local.stereoguard.settingsChanged")
    /// The running helper posts this after its state changes.
    public static let stateChanged = Notification.Name("local.stereoguard.stateChanged")

    public static func post(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(
            name, object: String(getuid()), userInfo: nil, deliverImmediately: true)
    }

    public static func observe(_ name: Notification.Name, _ body: @escaping () -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(forName: name, object: String(getuid()), queue: nil) { _ in body() }
    }
}

/// Gathers a status report. It only reads: no file is written and no audio
/// setting is changed.
public struct StatusComposer {
    private let paths: InstallationPaths
    private let audio: AudioSystem

    public init(paths: InstallationPaths, audio: AudioSystem = CoreAudioSystem()) {
        self.paths = paths; self.audio = audio
    }

    /// `helperLoaded` is what launchd says, when the caller asked it. The slower
    /// Bluetooth and battery readings are supplied by the caller, who knows how
    /// fresh they need to be.
    public func compose(helperLoaded: Bool? = nil, bluetooth: [StatusBluetooth] = [],
                        batteries: [String: Int] = [:], now: Date = Date()) -> StatusReport {
        var sources = StatusSources()
        sources.installed = paths.isInstalled
        sources.health = try? Storage.read(Health.self, from: paths.health)
        sources.helperAlive = sources.health?.isProcessAlive ?? false
        sources.helperLoaded = helperLoaded ?? sources.helperAlive
        sources.configuration = try? Storage.configuration(at: paths)
        sources.pause = Storage.pause(at: paths)
        sources.runningApps = AppPresence.runningApps()
        sources.audio = try? audio.snapshot()
        sources.clients = audio.inputClients(devices: sources.audio?.devices ?? [], runningApps: sources.runningApps)
        sources.bluetooth = bluetooth
        sources.batteries = batteries
        sources.knownDevices = (try? Storage.read([KnownDevice].self, from: paths.knownDevices)) ?? []
        sources.lastAudioDevice = try? Storage.read(LastAudioDevice.self, from: paths.lastAudioDevice)
        return StatusReport(sources, now: now)
    }
}
