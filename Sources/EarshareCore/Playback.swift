import CoreAudio
import Foundation

/// When Bluetooth headphones disconnect, macOS tells every player to pause, even if other
/// people are still listening through the shared output. This is what's needed to undo that.
public enum Playback {
    /// True while another app is sending sound out.
    public static func isActive() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        return AudioSystem.array(AudioSystem.system, AudioSystem.address(kAudioHardwarePropertyProcessObjectList), of: AudioObjectID.self)
            .contains { process in
                AudioSystem.value(process, AudioSystem.address(kAudioProcessPropertyIsRunningOutput), initial: UInt32(0)) == 1
                    && AudioSystem.value(process, AudioSystem.address(kAudioProcessPropertyPID), initial: pid_t(0)) != me
            }
    }

    /// Sends Play (not play/pause) to whatever app Control Center shows as now playing.
    /// macOS has no public call for this, so it uses the private MediaRemote framework and
    /// simply does nothing if a future macOS removes it.
    @discardableResult
    public static func resume() -> Bool {
        typealias SendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY),
              let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return false }
        let play: UInt32 = 0
        return unsafeBitCast(symbol, to: SendCommand.self)(play, nil)
    }
}
