import AVFoundation

extension GameCue {
    var file: String { self == .settle ? "land" : rawValue }
    var volume: Float {
        switch self {
        case .move: return 0.68
        case .flip: return 0.85
        case .settle: return 0.57
        case .pop: return 0.90
        case .land, .score: return 1
        }
    }
}

@MainActor
final class GameAudio {
    var muted = false {
        didSet {
            if muted { players.values.flatMap { $0 }.forEach { $0.stop() } }
        }
    }
    private var players: [String: [AVAudioPlayer]] = [:]

    func prepare() {
        guard players.isEmpty else { return }
        // Audio follows the hardware mute switch and can mix with other apps.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        for cue in [GameCue.land, .pop, .score, .move, .flip] {
            guard let url = Bundle.main.url(forResource: cue.file, withExtension: "wav") else { continue }
            players[cue.file] = (0..<4).compactMap { _ in
                guard let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
                player.prepareToPlay()
                return player
            }
        }
    }

    func play(_ cue: GameCue) {
        guard !muted, let pool = players[cue.file],
              let player = pool.first(where: { !$0.isPlaying }) ?? pool.first else { return }
        player.currentTime = 0
        player.volume = cue.volume
        player.play()
    }
}
