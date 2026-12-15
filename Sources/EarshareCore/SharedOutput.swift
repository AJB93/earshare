import CoreAudio
import Foundation

/// The one Core Audio "multi-output" device the app owns. Everything sent to it
/// is played by every member at once.
public enum SharedOutput {
    public static let uid = "com.adambroadbent.earshare.shared-output"
    private static let previousKey = "previousOutputUID"

    public static var deviceID: AudioObjectID? { AudioSystem.deviceID(forUID: uid) }

    /// A wired device has the steadiest clock and can't drop out, so it leads when there is one.
    private static func ordered(_ devices: [OutputDevice]) -> [OutputDevice] {
        devices.filter { !$0.isBluetooth } + devices.filter(\.isBluetooth)
    }

    // MARK: Silent clock

    private static let clockKey = "silentClock"

    /// The built-in speakers, while they are muted and only keeping time.
    public static var silentClockUID: String? {
        UserDefaults.standard.dictionary(forKey: clockKey)?["uid"] as? String
    }

    /// With only Bluetooth listeners, one of them would have to lead, and everyone's sound would
    /// drop out for longer when it disconnected. The muted built-in speakers lead instead.
    private static func withSteadyLeader(_ devices: [OutputDevice]) -> [OutputDevice] {
        let members = ordered(devices)
        guard let first = members.first, first.isBluetooth,
              let speakers = AudioSystem.outputs().first(where: \.isBuiltIn) else { return members }
        if silentClockUID != speakers.uid {
            releaseClock()
            let rate = AudioSystem.value(speakers.id, AudioSystem.address(kAudioDevicePropertyNominalSampleRate), initial: 0.0)
            UserDefaults.standard.set(["uid": speakers.uid, "muted": AudioSystem.isMuted(speakers.id), "rate": rate ?? 0], forKey: clockKey)
        }
        guard AudioSystem.setMuted(speakers.id, true) else {
            releaseClock()
            return members
        }
        return [speakers] + members
    }

    /// Puts the speakers back as they were. Call only once they've left the shared output,
    /// or have been picked as a listener.
    private static func releaseClock() {
        guard let saved = UserDefaults.standard.dictionary(forKey: clockKey) else { return }
        UserDefaults.standard.removeObject(forKey: clockKey)
        guard let uid = saved["uid"] as? String, let id = AudioSystem.deviceID(forUID: uid) else { return }
        if let rate = saved["rate"] as? Double, rate > 0, deviceID == nil {
            AudioSystem.set(id, AudioSystem.address(kAudioDevicePropertyNominalSampleRate), rate)
        }
        AudioSystem.setMuted(id, saved["muted"] as? Bool ?? false)
    }

    // MARK: Sharing

    public static func start(with devices: [OutputDevice]) async throws {
        removeLeftover()
        if let current = AudioSystem.defaultOutput(), let currentUID = AudioSystem.uid(of: current) {
            UserDefaults.standard.set(currentUID, forKey: previousKey)
        }

        let members = withSteadyLeader(devices)
        guard let leader = members.first else { return }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Earshare",
            kAudioAggregateDeviceUIDKey: uid,
            kAudioAggregateDeviceIsStackedKey: 1,
            kAudioAggregateDeviceMainSubDeviceKey: leader.uid,
            kAudioAggregateDeviceSubDeviceListKey: members.map { device -> [String: Any] in
                [kAudioSubDeviceUIDKey: device.uid,
                 kAudioSubDeviceDriftCompensationKey: device == leader ? 0 : 1]
            },
        ]
        var id = AudioObjectID(0)
        do {
            try AudioSystem.check(AudioHardwareCreateAggregateDevice(description as CFDictionary, &id), "Couldn't combine the headphones")
            matchSampleRate(id, members)
            try await makeDefault(id)
        } catch {
            if id != 0 { AudioHardwareDestroyAggregateDevice(id) }
            releaseClock()
            throw error
        }
    }

    /// Adds or removes people. Every write here can make Core Audio restart playback for
    /// everyone, so only what differs is written. `absent` are members who are out of range:
    /// keeping them in the list lets Core Audio drop and rejoin them by itself.
    public static func update(with devices: [OutputDevice], absent: [String] = []) async throws {
        guard let id = deviceID else { return }
        let members = withSteadyLeader(devices)
        guard let leader = members.first else { return }
        let wanted = members.map(\.uid) + absent
        if Set(wanted) != memberUIDs() {
            try AudioSystem.check(AudioSystem.set(id, AudioSystem.address(kAudioAggregateDevicePropertyFullSubDeviceList), wanted as CFArray),
                                  "Couldn't change who is listening")
            // Core Audio applies the new list asynchronously.
            try await Task.sleep(for: .milliseconds(300))
            if AudioSystem.string(id, kAudioAggregateDevicePropertyMainSubDevice) != leader.uid {
                AudioSystem.set(id, AudioSystem.address(kAudioAggregateDevicePropertyMainSubDevice), leader.uid as CFString)
            }
            setDriftCompensation(id, leaderUID: leader.uid)
            matchSampleRate(id, members)
        }
        if !devices.allSatisfy(\.isBluetooth) { releaseClock() }
        try await makeDefault(id)
    }

    /// Everyone in the shared device, including those out of range.
    public static func memberUIDs() -> Set<String> {
        guard let id = deviceID else { return [] }
        let list = AudioSystem.value(id, AudioSystem.address(kAudioAggregateDevicePropertyFullSubDeviceList),
                                     initial: nil as Unmanaged<CFArray>?)
        return Set((list??.takeRetainedValue() as? [String]) ?? [])
    }

    /// Removes the shared device. Restores the earlier output unless the user has since picked another.
    public static func stop() {
        defer { releaseClock() }
        guard let id = deviceID else { return }
        if AudioSystem.defaultOutput() == id {
            let previous = UserDefaults.standard.string(forKey: previousKey).flatMap(AudioSystem.deviceID(forUID:))
            let fallback = AudioSystem.outputs().first(where: \.isBuiltIn)?.id
            if let target = previous ?? fallback { try? AudioSystem.setDefaultOutput(target) }
        }
        AudioHardwareDestroyAggregateDevice(id)
    }

    /// Cleans up after a crash or force quit.
    public static func removeLeftover() { stop() }

    /// UIDs the shared device is really playing to now.
    public static func activeMemberUIDs() -> Set<String> {
        guard let id = deviceID else { return [] }
        return Set(AudioSystem.array(id, AudioSystem.address(kAudioAggregateDevicePropertyActiveSubDeviceList), of: AudioObjectID.self)
            .compactMap(AudioSystem.uid(of:)))
    }

    /// Drift lives on the aggregate's own sub-device objects, not on the real devices its
    /// "active sub-device list" returns. Setting it on those is silently ignored.
    private static func setDriftCompensation(_ id: AudioObjectID, leaderUID: String) {
        for sub in subDevices(id) {
            let drift: UInt32 = AudioSystem.uid(of: sub) == leaderUID ? 0 : 1
            let addr = AudioSystem.address(kAudioSubDevicePropertyDriftCompensation)
            if AudioSystem.value(sub, addr, initial: UInt32(0)) != drift { AudioSystem.set(sub, addr, drift) }
        }
    }

    private static func subDevices(_ id: AudioObjectID) -> [AudioObjectID] {
        AudioSystem.array(id, AudioSystem.address(kAudioObjectPropertyOwnedObjects), of: AudioObjectID.self)
            .filter { AudioSystem.value($0, AudioSystem.address(kAudioObjectPropertyClass), initial: AudioClassID(0)) == kAudioSubDeviceClassID }
    }

    /// How many members are being kept in step with the leader.
    public static func driftCorrectedCount() -> Int {
        guard let id = deviceID else { return 0 }
        return subDevices(id).filter {
            AudioSystem.value($0, AudioSystem.address(kAudioSubDevicePropertyDriftCompensation), initial: UInt32(0)) == 1
        }.count
    }

    private static func matchSampleRate(_ id: AudioObjectID, _ members: [OutputDevice]) {
        let common = [48000.0, 44100.0].first { rate in
            members.allSatisfy { device in
                AudioSystem.sampleRates(device.id).contains { $0.mMinimum <= rate && rate <= $0.mMaximum }
            }
        }
        let addr = AudioSystem.address(kAudioDevicePropertyNominalSampleRate)
        if let common, AudioSystem.value(id, addr, initial: 0.0) != common { AudioSystem.set(id, addr, common) }
    }

    /// A new device can take a moment before the system accepts it as the output.
    private static func makeDefault(_ id: AudioObjectID) async throws {
        for _ in 0..<15 {
            if AudioSystem.defaultOutput() == id { return }
            try? AudioSystem.setDefaultOutput(id)
            try await Task.sleep(for: .milliseconds(200))
        }
        if AudioSystem.defaultOutput() != id {
            throw AudioError(action: "macOS didn't accept the shared output", status: kAudioHardwareUnspecifiedError)
        }
    }
}
