import AVFAudio

/// Whether the user has allowed the microphone, as the keyboard can know it.
///
/// Only the app can ask, and iOS answers a running process from memory: a
/// keyboard that was already loaded goes on hearing "not asked yet" after the
/// user has said yes. So the app leaves the answer in the App Group. Taking the
/// permission back needs no such help, since iOS then ends both processes.
public enum VoicePermission {
    static let allowedKey = "voice.microphoneAllowed"

    /// Called by the app, which hears the answer first.
    public static func record(in defaults: UserDefaults? = AppGroup.sharedDefaults) {
        defaults?.set(AVAudioApplication.shared.recordPermission == .granted, forKey: allowedKey)
    }

    public static func isAllowed(in defaults: UserDefaults? = AppGroup.sharedDefaults) -> Bool {
        isAllowed(AVAudioApplication.shared.recordPermission, appSaysYes: defaults?.bool(forKey: allowedKey) ?? false)
    }

    /// The app's word counts only where this process has none of its own.
    static func isAllowed(_ own: AVAudioApplication.recordPermission, appSaysYes: Bool) -> Bool {
        own == .granted || (own == .undetermined && appSaysYes)
    }
}
