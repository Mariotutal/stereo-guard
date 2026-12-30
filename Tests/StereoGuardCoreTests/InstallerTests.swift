import Testing
import Foundation
@testable import StereoGuardCore

final class FakeService: LoginService {
    var loaded = false
    var failuresRemaining = 0
    var starts = 0
    var stops = 0
    func isLoaded() -> Bool { loaded }
    func stop() throws { stops += 1; loaded = false }
    func start(agent: URL) throws {
        starts += 1; loaded = true
        if failuresRemaining > 0 { failuresRemaining -= 1; throw GuardError("Simulated activation failure") }
    }
}

@Suite final class InstallerTests {
    var root: URL!
    var paths: InstallationPaths!
    var binary: URL!
    let config = try! Configuration(preferredInputUID: "test-built-in", blockedInputUIDs: ["test-headset"])

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("Mic Guard & \"test\"-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        paths = InstallationPaths(home: root)
        binary = root.appendingPathComponent("source-binary")
        try Data("new binary".utf8).write(to: binary)
    }
    deinit { try? FileManager.default.removeItem(at: root) }

    @Test func testStagingEscapesPathsAndDoesNotActivateService() throws {
        let service = FakeService()
        try Installer(paths: paths).install(binary: binary, configuration: config, service: service, stageOnly: true)
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: paths.agent), format: nil) as! [String: Any]
        #expect(plist["ProgramArguments"] as? [String] == [paths.executable.path, "run"])
        #expect(plist["KeepAlive"] as? Bool == true)
        #expect(service.starts == 0)
        #expect(try Storage.configuration(at: paths) == config)
        let attributes = try FileManager.default.attributesOfItem(atPath: paths.configuration.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }
    @Test func testUpgradePreservesPauseAndRestartsLoadedService() throws {
        let installer = Installer(paths: paths)
        try installer.install(binary: binary, configuration: config, service: nil, stageOnly: true)
        let pause = PauseState(paused: true, until: Date(timeIntervalSince1970: 2_000_000_000))
        try Storage.write(pause, to: paths.pause)
        let remembered = [KnownDevice(name: "USB Mic", uid: "usb-mic", bluetooth: false, continuity: false)]
        try Storage.write(remembered, to: paths.knownDevices)
        // A file this version knows nothing about must survive too.
        let future = paths.directory.appendingPathComponent("future.json")
        try Data("{}".utf8).write(to: future)
        // Settings saved by 0.7.0 stay byte for byte the same.
        let old = Data(#"{"version":3,"preferredInputUID":"kept-mic","blockedInputUID":""}"#.utf8)
        try old.write(to: paths.configuration)
        let service = FakeService(); service.loaded = true
        try installer.install(binary: binary, configuration: nil, service: service)
        #expect(service.stops == 1); #expect(service.starts == 1)
        #expect(FileManager.default.fileExists(atPath: future.path))
        #expect(try Data(contentsOf: paths.configuration) == old)
        #expect(!FileManager.default.fileExists(atPath: paths.previousExecutable.path))
        #expect(Storage.pause(at: paths) == pause)
        #expect(try Storage.read([KnownDevice].self, from: paths.knownDevices) == remembered)
    }
    @Test func testFailedUpgradeRestoresOldBinaryConfigPlistAndLoadedState() throws {
        let installer = Installer(paths: paths)
        try installer.install(binary: binary, configuration: config, service: nil, stageOnly: true)
        try Data("old binary".utf8).write(to: paths.executable)
        let oldAgent = try Data(contentsOf: paths.agent)
        let service = FakeService(); service.loaded = true; service.failuresRemaining = 1
        let changed = try Configuration(preferredInputUID: "new-mic", blockedInputUIDs: ["new-headset"])
        #expect(throws: (any Error).self) { _ = try installer.install(binary: binary, configuration: changed, service: service) }
        #expect(try String(contentsOf: paths.executable, encoding: .utf8) == "old binary")
        #expect(try Storage.configuration(at: paths) == config)
        #expect(try Data(contentsOf: paths.agent) == oldAgent)
        #expect(service.loaded); #expect(service.starts == 2)
    }
    @Test func testFreshActivationFailureLeavesNoInstalledFilesOrService() throws {
        let service = FakeService(); service.failuresRemaining = 1
        #expect(throws: (any Error).self) { _ = try Installer(paths: paths).install(binary: binary, configuration: config, service: service) }
        #expect(!(service.loaded))
        #expect(!(FileManager.default.fileExists(atPath: paths.directory.path)))
        #expect(!(FileManager.default.fileExists(atPath: paths.agent.path)))
    }
    @Test func testUnreadableSettingsOrMissingBinaryDoNotStopExistingHelper() throws {
        let installer = Installer(paths: paths)
        try installer.install(binary: binary, configuration: config, service: nil, stageOnly: true)
        // Left over from an interrupted install; it must never be used as the backup.
        try Data("stale".utf8).write(to: paths.previousExecutable)
        let service = FakeService(); service.loaded = true
        let missing = root.appendingPathComponent("missing")
        #expect(throws: (any Error).self) { try installer.install(binary: missing, configuration: nil, service: service) }
        try Data("broken JSON".utf8).write(to: paths.configuration)
        #expect(throws: (any Error).self) { try installer.install(binary: self.binary, configuration: nil, service: service) }
        #expect(service.stops == 0)
        #expect(try String(contentsOf: paths.executable, encoding: .utf8) == "new binary")
    }
    @Test func testInstallingTheInstalledHelperOverItselfWorks() throws {
        let installer = Installer(paths: paths)
        try installer.install(binary: binary, configuration: config, service: nil, stageOnly: true)
        try installer.install(binary: paths.executable, configuration: nil, service: nil, stageOnly: true)
        #expect(try String(contentsOf: paths.executable, encoding: .utf8) == "new binary")
    }
    @Test func testDamagedPauseFileDoesNotSwitchProtectionOff() throws {
        try Storage.write(PauseState(paused: true), to: paths.pause)
        #expect(Storage.pause(at: paths).paused)
        try Data("broken".utf8).write(to: paths.pause)
        #expect(Storage.pause(at: paths) == PauseState())
    }
    @Test func testConcurrentSettingsChangesAreAllKept() throws {
        try Storage.write(try Configuration(preferredInputUID: "mic"), to: paths.configuration)
        let paths = self.paths!
        DispatchQueue.concurrentPerform(iterations: 40) { index in
            try? Storage.updateConfiguration(at: paths) {
                try ConfigurationChange { $0.addFallbacks = ["f\(index)"] }.apply(to: &$0, devices: [])
            }
        }
        #expect(try Storage.configuration(at: paths).fallbackInputUIDs.count == 40)
    }
    @Test func testUninstallIsIdempotent() throws {
        let service = FakeService(); service.loaded = true
        let installer = Installer(paths: paths)
        try installer.install(binary: binary, configuration: config, service: nil, stageOnly: true)
        try installer.uninstall(service: service)
        try installer.uninstall(service: service)
        #expect(service.stops == 1)
        #expect(!(FileManager.default.fileExists(atPath: paths.directory.path)))
    }
}
