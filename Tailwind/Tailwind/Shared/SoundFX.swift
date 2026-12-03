import AVFoundation
import Foundation

/// Short sound effects. Off unless turned on in Settings, and they follow the
/// silent switch (ambient audio mixes with music instead of stopping it).
enum SoundFX: String {
    case chime, tear, ding

    private static var players: [SoundFX: AVAudioPlayer] = [:]
    private static var warming = false

    /// Sets up the audio session and loads the sounds off the main thread,
    /// once, at launch. Doing it on the first play blocked the main thread
    /// (AVAudioSession warns about it) and made the first sound late.
    static func warmUp() {
        guard UserPrefs.shared.settings.soundEffects, !warming, players.isEmpty else { return }
        warming = true
        let names = [SoundFX.chime, .tear, .ding].map(\.rawValue)
        Task.detached(priority: .utility) {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.ambient, options: [.mixWithOthers])
            try? session.setActive(true)
            var loaded: [String: AVAudioPlayer] = [:]
            for name in names {
                guard let url = Bundle.main.url(forResource: name, withExtension: "wav"),
                      let player = try? AVAudioPlayer(contentsOf: url) else { continue }
                player.prepareToPlay()
                loaded[name] = player
            }
            let ready = loaded
            await MainActor.run {
                for (name, player) in ready {
                    if let fx = SoundFX(rawValue: name) { players[fx] = player }
                }
                warming = false
            }
        }
    }

    func play(volume: Float = 0.7) {
        guard UserPrefs.shared.settings.soundEffects else { return }
        // Not loaded yet (sounds just turned on): load now, play next time.
        guard let player = Self.players[self] else {
            Self.warmUp()
            return
        }
        // Off the main thread: play() can reactivate the audio session,
        // which blocks (AVAudioSession warned about it on every sound).
        Self.queue.async {
            player.volume = volume
            player.currentTime = 0
            player.play()
        }
    }

    private static let queue = DispatchQueue(label: "Tailwind.sound", qos: .userInitiated)
}
