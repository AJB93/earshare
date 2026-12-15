import AppKit
import EarshareCore

struct Listener: Identifiable, Equatable {
    /// Bluetooth address for headphones, Core Audio UID for anything else.
    let id: String
    let name: String
    let isBluetooth: Bool
    /// nil while the headphones aren't connected.
    var device: OutputDevice?

    var symbol: String {
        if isBluetooth { return name.localizedCaseInsensitiveContains("airpods") ? "airpods" : "headphones" }
        return device?.isBuiltIn == true ? "laptopcomputer" : "hifispeaker"
    }
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    enum State { case idle, starting, sharing }

    @Published private(set) var state = State.idle
    @Published private(set) var listeners: [Listener] = []
    @Published private(set) var selected: Set<String>
    @Published private(set) var connecting: Set<String> = []
    @Published private(set) var volumes: [String: Float] = [:]
    @Published var message: String?

    var headphones: [Listener] { listeners.filter(\.isBluetooth) }
    var others: [Listener] { listeners.filter { !$0.isBluetooth } }
    var members: [Listener] { listeners.filter { selected.contains($0.id) } }

    /// Last Core Audio UID seen for each listener, so they can be kept as members while away.
    private var knownUIDs: [String: String] = [:]
    private var appearedAt: [String: Date] = [:]
    private var lastPlayingAt = Date.distantPast
    private var volumeTouchedAt = Date.distantPast
    private var updating = false
    private var updateAgain = false

    private init() {
        selected = Set(UserDefaults.standard.stringArray(forKey: "selected") ?? [])
        SharedOutput.removeLeftover()
        refresh()
        AudioSystem.observeDevices { MainActor.assumeIsolated { Model.shared.systemChanged() } }
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                Model.shared.refreshVolumes()
                Model.shared.notePlayback()
            }
        }
    }

    // MARK: Who's here

    func refresh() {
        let outputs = AudioSystem.outputs()
        let now = Date()
        appearedAt = Dictionary(uniqueKeysWithValues: outputs.map { ($0.uid, appearedAt[$0.uid] ?? now) })

        var found = Bluetooth.pairedHeadphones().map { paired in
            Listener(id: paired.address, name: paired.name, isBluetooth: true,
                     device: outputs.first { $0.isBluetooth && Bluetooth.normalise($0.uid).hasPrefix(paired.address) })
        }
        // LE Audio headphones and the like may be connected without appearing in the paired list.
        let claimed = Set(found.compactMap { $0.device?.uid })
        found += outputs.filter { !claimed.contains($0.uid) }.map {
            Listener(id: $0.uid, name: $0.name, isBluetooth: $0.isBluetooth, device: $0)
        }
        found.sort {
            ($0.device == nil ? 1 : 0, $0.name.lowercased()) < ($1.device == nil ? 1 : 0, $1.name.lowercased())
        }
        for listener in found { if let device = listener.device { knownUIDs[listener.id] = device.uid } }
        if found != listeners { listeners = found }
        refreshVolumes(force: true)
    }

    private func refreshVolumes(force: Bool = false) {
        // Leave the slider alone while it's being dragged.
        guard force || Date().timeIntervalSince(volumeTouchedAt) > 1.5 else { return }
        var current: [String: Float] = [:]
        for listener in listeners {
            if let device = listener.device { current[listener.id] = AudioSystem.volume(device.id) }
        }
        if current != volumes { volumes = current }
    }

    func setVolume(_ volume: Float, for listener: Listener) {
        guard let device = listener.device else { return }
        volumeTouchedAt = Date()
        volumes[listener.id] = volume
        AudioSystem.setVolume(device.id, volume)
    }

    private func notePlayback() {
        if state == .sharing, Playback.isActive() { lastPlayingAt = Date() }
    }

    /// macOS pauses the movie when headphones disconnect. Carry on for whoever is left,
    /// unless it was already paused.
    private func resumeAfterDropout() {
        guard Date().timeIntervalSince(lastPlayingAt) < 2.5 else { return }
        Task {
            // The pause arrives a fraction of a second after the disconnect.
            try? await Task.sleep(for: .seconds(1))
            if state == .sharing { Playback.resume() }
        }
    }

    private func systemChanged() {
        let before = Set(members.filter { $0.device != nil }.map(\.id))
        refresh()
        guard state == .sharing else { return }

        let present = Set(members.compactMap { $0.device?.uid })
        if present.isEmpty {
            stop()
            message = "Everyone's headphones disconnected, so sharing stopped."
            return
        }
        if members.contains(where: { $0.device == nil && before.contains($0.id) }) { resumeAfterDropout() }
        // Core Audio drops and rejoins existing members by itself. Stepping in would
        // make everyone else's sound stutter, so only act for someone new.
        if !present.isSubset(of: SharedOutput.memberUIDs()) { applyMembers() }

        guard !updating, let current = AudioSystem.defaultOutput(), current != SharedOutput.deviceID else { return }
        // macOS likes to jump to headphones the moment they connect. Take the sound back
        // in that case; otherwise the person chose another output on purpose.
        let uid = AudioSystem.uid(of: current) ?? ""
        if let appeared = appearedAt[uid], Date().timeIntervalSince(appeared) < 10 {
            applyMembers()
        } else {
            stop()
            message = "Sharing stopped because the Mac's sound output was changed."
        }
    }

    // MARK: Actions

    func toggle(_ listener: Listener) {
        guard state != .starting else { return }
        message = nil
        if selected.remove(listener.id) == nil { selected.insert(listener.id) }
        UserDefaults.standard.set(Array(selected), forKey: "selected")
        guard state == .sharing else { return }

        if members.compactMap(\.device).isEmpty {
            stop()
        } else if selected.contains(listener.id), listener.device == nil {
            Task { await connect([listener]) }   // joins through systemChanged()
        } else {
            applyMembers()
        }
    }

    func start() {
        guard state == .idle, members.count >= 2 else { return }
        state = .starting
        message = nil
        Task {
            await connect(members.filter { $0.device == nil })
            let devices = members.compactMap(\.device)
            guard devices.count >= 2 else {
                state = .idle
                return
            }
            do {
                try await SharedOutput.start(with: devices)
                state = .sharing
                systemChanged()
            } catch {
                SharedOutput.stop()
                state = .idle
                message = error.localizedDescription
            }
        }
    }

    func stop() {
        state = .idle
        SharedOutput.stop()
    }

    private func connect(_ missing: [Listener]) async {
        var failed: [String] = []
        // One at a time: the Bluetooth radio handles parallel connection requests poorly.
        for listener in missing where listener.isBluetooth {
            connecting.insert(listener.id)
            var arrived = false
            if await Bluetooth.connect(address: listener.id) {
                for _ in 0..<20 {
                    refresh()
                    arrived = listeners.first { $0.id == listener.id }?.device != nil
                    if arrived { break }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
            connecting.remove(listener.id)
            if !arrived { failed.append(listener.name) }
        }
        if !failed.isEmpty {
            message = "Couldn't reach \(failed.formatted()). Make sure they're switched on, nearby and not connected to a phone, then try again."
        }
    }

    /// Runs one change at a time, then once more if something changed meanwhile.
    private func applyMembers() {
        updateAgain = true
        guard !updating else { return }
        updating = true
        Task {
            while updateAgain, state == .sharing {
                updateAgain = false
                let devices = members.compactMap(\.device)
                if devices.isEmpty { break }
                let absent = members.filter { $0.device == nil }.compactMap { knownUIDs[$0.id] }
                do { try await SharedOutput.update(with: devices, absent: absent) } catch { message = error.localizedDescription }
            }
            updating = false
        }
    }

    func openBluetoothSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
    }
}
