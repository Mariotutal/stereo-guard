import Foundation
import IOBluetooth
import StereoGuardCore

/// Bluetooth inventory and user-requested connection changes. The long-running
/// helper never uses this; only one-shot commands and the menu's list do.
public enum BluetoothRadio {
    public static func devices() throws -> [BluetoothDevice] {
        let result = try Subprocess.run("/usr/sbin/system_profiler", ["-json", "SPBluetoothDataType"], timeout: 6)
        guard result.status == 0 else { throw GuardError("macOS did not return the Bluetooth device list.") }
        return try BluetoothCatalog.parse(result.output)
    }

    /// Changes the connection. A nil `connected` means the opposite of now.
    /// Returns whether the device is connected afterwards.
    @discardableResult
    public static func setConnected(_ match: BluetoothDevice, _ connected: Bool?) throws -> Bool {
        guard let device = IOBluetoothDevice(addressString: match.address) else {
            throw GuardError("Could not open the Bluetooth device \(match.name).")
        }
        let target = connected ?? !device.isConnected()
        if device.isConnected() == target { return target }
        let result = ResultBox()
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            result.status = target ? device.openConnection() : device.closeConnection()
            finished.signal()
        }
        let verb = target ? "connect" : "disconnect"
        guard finished.wait(timeout: .now() + 10) == .success else {
            throw GuardError("Bluetooth \(verb) for \(match.name) did not finish in time.")
        }
        guard result.status == kIOReturnSuccess else { throw GuardError("Bluetooth \(verb) failed for \(match.name).") }
        return target
    }
}

private final class ResultBox: @unchecked Sendable {
    var status: IOReturn = kIOReturnError
}
