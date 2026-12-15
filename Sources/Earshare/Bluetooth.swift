import Foundation
import IOBluetooth

struct PairedHeadphones: Equatable {
    /// Same form Core Audio uses at the start of its device UID: "AA-BB-CC-DD-EE-FF".
    let address: String
    let name: String
}

@MainActor
enum Bluetooth {
    static func pairedHeadphones() -> [PairedHeadphones] {
        let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return devices.compactMap { device in
            guard device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio),
                  let address = device.addressString else { return nil }
            return PairedHeadphones(address: normalise(address), name: device.name ?? "Bluetooth headphones")
        }
    }

    /// Asks the headphones to connect. Success shows up as a new Core Audio output.
    static func connect(address: String) async -> Bool {
        guard let device = IOBluetoothDevice(addressString: address) else { return false }
        if device.isConnected() { return true }
        return await withCheckedContinuation { continuation in
            let attempt = Attempt { continuation.resume(returning: $0) }
            attempt.begin(device)
        }
    }

    static func normalise(_ address: String) -> String {
        address.uppercased().replacingOccurrences(of: ":", with: "-")
    }

    /// Delegate for one asynchronous connection; keeps itself alive until the answer comes.
    private final class Attempt: NSObject {
        private var finish: ((Bool) -> Void)?
        private var keepAlive: Attempt?

        init(finish: @escaping (Bool) -> Void) { self.finish = finish }

        func begin(_ device: IOBluetoothDevice) {
            keepAlive = self
            if device.openConnection(self) != kIOReturnSuccess { end(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.end(false) }
        }

        @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
            DispatchQueue.main.async { self.end(status == kIOReturnSuccess) }
        }

        private func end(_ ok: Bool) {
            finish?(ok)
            finish = nil
            keepAlive = nil
        }
    }
}
