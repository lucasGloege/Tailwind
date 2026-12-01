import AVFoundation
import Foundation

/// Short sound effects. Off unless turned on in Settings, and they follow the
/// silent switch (ambient audio mixes with music instead of stopping it).
enum SoundFX: String {
    case chime, tear, ding

    private static var players: [SoundFX: AVAudioPlayer] = [:]
    private static var sessionReady = false

    func play(volume: Float = 0.7) {
        guard UserPrefs.shared.settings.soundEffects else { return }
        if !Self.sessionReady {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            Self.sessionReady = true
        }
        let player: AVAudioPlayer
        if let cached = Self.players[self] {
            player = cached
        } else {
            guard let url = Bundle.main.url(forResource: rawValue, withExtension: "wav"),
                  let made = try? AVAudioPlayer(contentsOf: url) else { return }
            made.prepareToPlay()
            Self.players[self] = made
            player = made
        }
        player.volume = volume
        player.currentTime = 0
        player.play()
    }
}
