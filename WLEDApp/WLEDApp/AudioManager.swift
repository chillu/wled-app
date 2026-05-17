import AVFoundation
import SwiftUI

/**
 * Audio manager for one-off LED effects.
 * Pre-loads bundled audio files so playback starts instantly with no decode delay.
 * To add a new sound: drop the audio file into the app bundle and register
 * its effect name → filename mapping in `audioRegistry`.
 */
class AudioManager: NSObject, ObservableObject {
    static let shared = AudioManager()

    private var players: [String: AVAudioPlayer] = [:]
    private var isEnabled = false

    /// Effect name → bundled audio filename (without extension).
    /// All referenced files must exist in the app bundle.
    private let audioRegistry: [String: String] = [
        "Lightning": "thunder-clap"
    ]

    private override init() {
        super.init()
    }

    func configure(enabled: Bool) {
        guard enabled != isEnabled else { return }
        self.isEnabled = enabled

        if enabled {
            configureSession()
            preloadAll()
        } else {
            players.values.forEach { $0.stop() }
            players.removeAll()
        }
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            print("Audio session configuration failed: \(error.localizedDescription)")
        }
    }

    private func preloadAll() {
        for (effectName, filename) in audioRegistry {
            guard let url = Bundle.main.url(forResource: filename, withExtension: "mp3") else {
                print("Audio file '\(filename).mp3' not found in bundle for effect '\(effectName)'")
                continue
            }

            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = self
                player.prepareToPlay()
                players[effectName] = player
            } catch {
                print("Failed to preload audio '\(filename).mp3': \(error.localizedDescription)")
            }
        }
    }

    /// Play the audio associated with the given effect name, if one is registered and audio is enabled.
    func play(for effectName: String) {
        guard isEnabled, let player = players[effectName] else { return }
        player.currentTime = 0
        player.play()
    }

    /// Returns the list of effect names that have bundled audio available.
    var supportedEffectNames: [String] {
        Array(audioRegistry.keys)
    }
}

extension AudioManager: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        // Players stay alive for instant replays
    }
}
