import AVFoundation

/// Звуковые эффекты. Файлы Sounds/*.wav заранее загружаются в память,
/// на каждый звук — несколько плееров, чтобы одинаковые звуки могли накладываться.
final class SoundPlayer {
    static let shared = SoundPlayer()

    private var players: [String: [AVAudioPlayer]] = [:]
    private let names = ["coin", "crystal", "star", "hit", "chest", "win", "lose", "start", "place"]

    private init() {
        // .ambient — звук не прерывает музыку пользователя и выключается переключателем «без звука»
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds")
                    ?? Bundle.main.url(forResource: name, withExtension: "wav") else { continue }
            players[name] = (0..<3).compactMap { _ in
                let p = try? AVAudioPlayer(contentsOf: url)
                p?.prepareToPlay()
                return p
            }
        }
    }

    func play(_ name: String) {
        guard let list = players[name], !list.isEmpty else { return }
        let player = list.first(where: { !$0.isPlaying }) ?? list[0]
        player.currentTime = 0
        player.play()
    }
}
