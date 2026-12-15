// Shares silence across two real outputs and checks each is running. Restores the original output.
import AVFoundation
import EarshareCore

func expect(_ ok: Bool, _ what: String) {
    print(ok ? "PASS" : "FAIL", what)
    if !ok { SharedOutput.stop(); exit(1) }
}

guard SharedOutput.deviceID == nil else { print("Earshare is sharing right now; stop it first"); exit(2) }
// Pass "bluetooth" to test on connected headphones only.
let bluetoothOnly = CommandLine.arguments.contains("bluetooth")
let outputs = AudioSystem.outputs().filter { !bluetoothOnly || $0.isBluetooth }
print("Outputs:", outputs.map(\.name))
guard outputs.count >= 2 else { print("Needs two outputs"); exit(2) }
let pair = Array(outputs.prefix(2))
let original = AudioSystem.defaultOutput()
let speakers = AudioSystem.outputs().first(where: \.isBuiltIn)
let speakersMuted = speakers.map { AudioSystem.isMuted($0.id) }
/// Listeners, plus the muted speakers when they're keeping time.
func members(_ devices: [OutputDevice]) -> Set<String> {
    Set(devices.map(\.uid) + [SharedOutput.silentClockUID].compactMap { $0 })
}
let volumes = pair.map { AudioSystem.volume($0.id) }

try await SharedOutput.start(with: pair)
expect(AudioSystem.defaultOutput() == SharedOutput.deviceID, "shared output is the Mac's output")
expect(SharedOutput.activeMemberUIDs() == members(pair), "both devices are members")

if bluetoothOnly, let speakers {
    expect(SharedOutput.silentClockUID == speakers.uid && AudioSystem.isMuted(speakers.id), "muted speakers keep time")
}

// A separate player, the way a movie app would be. The file is silent.
let file = FileManager.default.temporaryDirectory.appending(path: "earshare-silence.wav")
do {
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000 * 20)!
    buffer.frameLength = buffer.frameCapacity
    try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
}
let player = Process()
player.executableURL = URL(filePath: "/usr/bin/afplay")
player.arguments = [file.path]
try player.run()
try await Task.sleep(for: .seconds(2))
expect(pair.allSatisfy { AudioSystem.isRunning($0.id) }, "both devices are playing together")

try await SharedOutput.update(with: [pair[0]])
expect(SharedOutput.activeMemberUIDs() == members([pair[0]]), "one person can leave")
try await SharedOutput.update(with: pair)
expect(SharedOutput.activeMemberUIDs() == members(pair), "and rejoin")
expect(SharedOutput.driftCorrectedCount() == members(pair).count - 1, "and are kept in step after rejoining")
expect(player.isRunning, "playback survived people leaving and joining")
player.terminate()

SharedOutput.stop()
try await Task.sleep(for: .milliseconds(500))
expect(AudioSystem.defaultOutput() == original, "original output restored")
expect(speakers.map { AudioSystem.isMuted($0.id) } == speakersMuted, "speakers' mute setting restored")
expect(SharedOutput.deviceID == nil, "shared output removed")
expect(pair.map { AudioSystem.volume($0.id) } == volumes, "volumes untouched")
