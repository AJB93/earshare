import CoreAudio
import Foundation

public struct AudioError: LocalizedError {
    public let action: String
    public let status: OSStatus
    public var errorDescription: String? { "\(action) (Core Audio error \(status))." }
}

public struct OutputDevice: Identifiable, Equatable {
    public let id: AudioObjectID
    public let uid: String
    public let name: String
    public let transport: UInt32

    public var isBluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
    public var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
}

/// Thin wrappers around the Core Audio C API.
public enum AudioSystem {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func check(_ status: OSStatus, _ action: String) throws {
        if status != noErr { throw AudioError(action: action, status: status) }
    }

    /// Reads a plain-data (non-reference) value.
    static func value<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, initial: T) -> T? {
        var addr = addr, result = initial, size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &result) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0.baseAddress!)
        }
        return status == noErr ? result : nil
    }

    static func array<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, of: T.Type) -> [T] {
        var addr = addr, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        let capacity = Int(size) / MemoryLayout<T>.stride
        return [T](unsafeUninitializedCapacity: capacity) { buffer, count in
            let ok = AudioObjectGetPropertyData(object, &addr, 0, nil, &size, buffer.baseAddress!) == noErr
            count = ok ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var ref: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ref) == noErr else { return nil }
        return ref?.takeRetainedValue() as String?
    }

    @discardableResult
    static func set<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, _ value: T) -> OSStatus {
        var addr = addr, value = value
        return withUnsafeBytes(of: &value) {
            AudioObjectSetPropertyData(object, &addr, 0, nil, UInt32($0.count), $0.baseAddress!)
        }
    }

    static func isSettable(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress) -> Bool {
        var addr = addr, settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &addr)
            && AudioObjectIsPropertySettable(object, &addr, &settable) == noErr && settable.boolValue
    }

    // MARK: Devices

    static func allDeviceIDs() -> [AudioObjectID] {
        array(system, address(kAudioHardwarePropertyDevices), of: AudioObjectID.self)
    }

    public static func uid(of id: AudioObjectID) -> String? { string(id, kAudioDevicePropertyDeviceUID) }

    public static func deviceID(forUID uid: String) -> AudioObjectID? {
        allDeviceIDs().first { self.uid(of: $0) == uid }
    }

    /// Real outputs only: aggregates and virtual devices are left out.
    public static func outputs() -> [OutputDevice] {
        allDeviceIDs().compactMap { id in
            let streams = array(id, address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput), of: AudioObjectID.self)
            guard !streams.isEmpty, let uid = uid(of: id), let name = string(id, kAudioObjectPropertyName),
                  let transport = value(id, address(kAudioDevicePropertyTransportType), initial: UInt32(0)),
                  transport != kAudioDeviceTransportTypeAggregate,
                  transport != kAudioDeviceTransportTypeAutoAggregate,
                  transport != kAudioDeviceTransportTypeVirtual else { return nil }
            return OutputDevice(id: id, uid: uid, name: name, transport: transport)
        }
    }

    public static func defaultOutput() -> AudioObjectID? {
        value(system, address(kAudioHardwarePropertyDefaultOutputDevice), initial: AudioObjectID(0)).flatMap { $0 == 0 ? nil : $0 }
    }

    public static func setDefaultOutput(_ id: AudioObjectID) throws {
        try check(set(system, address(kAudioHardwarePropertyDefaultOutputDevice), id), "Couldn't switch the Mac's sound output")
    }

    public static func isRunning(_ id: AudioObjectID) -> Bool {
        value(id, address(kAudioDevicePropertyDeviceIsRunningSomewhere), initial: UInt32(0)) == 1
    }

    /// Calls back on the main queue, for the life of the process.
    public static func observeDevices(_ handler: @escaping () -> Void) {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var addr = address(selector)
            AudioObjectAddPropertyListenerBlock(system, &addr, .main) { _, _ in handler() }
        }
    }

    // MARK: Volume

    /// Some devices have one main control, others one per channel.
    private static func volumeAddresses(_ id: AudioObjectID) -> [AudioObjectPropertyAddress] {
        let make = { address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, $0) }
        let main = make(kAudioObjectPropertyElementMain)
        if isSettable(id, main) { return [main] }
        return [make(1), make(2)].filter { isSettable(id, $0) }
    }

    /// nil when the device has no software volume (most HDMI screens).
    public static func volume(_ id: AudioObjectID) -> Float? {
        let values = volumeAddresses(id).compactMap { value(id, $0, initial: Float32(0)) }
        return values.isEmpty ? nil : values.reduce(0, +) / Float(values.count)
    }

    public static func setVolume(_ id: AudioObjectID, _ volume: Float) {
        for addr in volumeAddresses(id) { set(id, addr, Float32(min(max(volume, 0), 1))) }
    }

    private static let muteAddress = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)

    public static func isMuted(_ id: AudioObjectID) -> Bool { value(id, muteAddress, initial: UInt32(0)) == 1 }

    /// False if the device didn't end up in the requested state.
    @discardableResult
    static func setMuted(_ id: AudioObjectID, _ muted: Bool) -> Bool {
        if isMuted(id) != muted, isSettable(id, muteAddress) { set(id, muteAddress, UInt32(muted ? 1 : 0)) }
        return isMuted(id) == muted
    }

    static func sampleRates(_ id: AudioObjectID) -> [AudioValueRange] {
        array(id, address(kAudioDevicePropertyAvailableNominalSampleRates), of: AudioValueRange.self)
    }
}
