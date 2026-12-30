import Foundation
import IOBluetooth
import MicGuardCore

enum BluetoothRadio {
    static func devices() -> [BluetoothDevice] {
        BluetoothCatalog.parse(systemProfiler())
    }

    static func statusDevices() -> [StatusBluetooth] {
        devices().map { StatusBluetooth(name: $0.name, connected: $0.connected, audio: $0.isAudio) }
    }

    static func connect(named name: String) throws {
        try setConnected(named: name, connected: true)
    }

    static func disconnect(named name: String) throws {
        try setConnected(named: name, connected: false)
    }

    private static func setConnected(named name: String, connected: Bool) throws {
        guard let match = devices().first(where: { $0.name == name }) else {
            throw GuardError("No paired Bluetooth device named \(name).")
        }
        guard !match.address.isEmpty else {
            throw GuardError("macOS did not report a usable address for \(name).")
        }
        guard let device = IOBluetoothDevice(addressString: match.address) else {
            throw GuardError("Could not open the Bluetooth device \(name).")
        }
        if device.isConnected() == connected { return }
        let box = BluetoothResultBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            box.status = connected ? device.openConnection() : device.closeConnection()
            group.leave()
        }
        if group.wait(timeout: .now() + 8) == .timedOut {
            throw GuardError("Bluetooth \(connected ? "connect" : "disconnect") for \(name) did not finish in time.")
        }
        guard box.status == kIOReturnSuccess else {
            throw GuardError("Bluetooth \(connected ? "connect" : "disconnect") failed for \(name).")
        }
    }

    private static func systemProfiler() -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return "" }
        let box = BluetoothOutputBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let deadline = Date().addingTimeInterval(4)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            group.wait()
            return ""
        }
        group.wait()
        return String(decoding: box.data, as: UTF8.self)
    }
}

private final class BluetoothResultBox {
    var status: IOReturn = kIOReturnError
}

private final class BluetoothOutputBox {
    var data = Data()
}
