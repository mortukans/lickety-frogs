import Foundation
import UIKit

/// Sound events of the play field (sound table of GAME-DESIGN.md section 8, mix levels from 09_AUDIO/sounds.json).
enum PlaySound {
    case hop, splash, splashSoft, tongueFlick, tongueBack, candyPop(run: Int), iceCrack, burp, ribbit, ribbitLow
    case coin, unlock, combo(Int), hint, win, fail
}

enum PlayHaptic {
    case light, soft, medium, rigid, error, success
}

extension SoundName {
    static let hop = SoundName("hop")
    static let splash = SoundName("splash")
    static let tongueFlick = SoundName("tongue_flick")
    static let burp = SoundName("burp")
    static let ribbit = SoundName("ribbit")
    static let iceCrack = SoundName("ice_crack")

    /// The files that have variants. `hop` is variant 1, `hop_1` ... `hop_3` the others (sounds.json).
    static let variants: [String: Int] = ["hop": 3, "splash": 2, "tongue_flick": 4, "burp": 3, "ribbit": 3,
                                          "ice_crack": 2, "coin": 3, "button": 3]

    /// Everything the play field may play, with variants. GameApp passes this to `GameServices(gameSounds:)`.
    static let lickety: [SoundName] = {
        var all: [SoundName] = []
        for (name, count) in SoundName.variants {
            all.append(SoundName(name))
            for index in 1...count { all.append(SoundName("\(name)_\(index)")) }
        }
        all += (1...5).map { SoundName("candy_pop_\($0)") }
        return all
    }()
}

/// Picks variants (random, never the same twice), keeps the minimum gaps of audio.js and ducks the music.
@MainActor
final class PlaySoundPlayer {
    private weak var audio: AudioManager?
    private var lastVariant: [String: Int] = [:]
    private var lastAt: [String: TimeInterval] = [:]
    /// The music volume without ducking. Shared, because each level makes a new player (R01 B-020).
    private static var normalMusic: Float?
    private var duckTask: Task<Void, Never>?

    init(audio: AudioManager?) {
        self.audio = audio
    }

    func play(_ sound: PlaySound, volume factor: Float = 1) {
        switch sound {
        case .hop: fire("hop", 0.70 * factor)
        case .splash: fire("splash", 0.70 * factor, gap: 0.04)
        case .splashSoft: fire("splash", 0.70 * 0.45 * factor, gap: 0.04)
        case .tongueFlick: fire("tongue_flick", 0.55 * factor, gap: 0.05)
        case .tongueBack: fire("tongue_flick", 0.55 * 0.5 * factor, gap: 0.05, rate: 0.8)
        case .candyPop(let run):
            // audio.js: the pitch rises with the run; the five files are the five steps.
            let step = min(5, 1 + Int(Double(min(1.1, Double(run) * 0.022)) / 0.21))
            if fire("candy_pop_\(step)", 0.70 * factor, gap: 0.062, key: "candy_pop", variants: false), factor >= 0.99 {
                duck(0.5, seconds: 0.7)
            }
        case .iceCrack: fire("ice_crack", 0.70 * factor)
        case .burp: fire("burp", 0.65 * factor)
        case .ribbit: fire("ribbit", 0.65 * factor)
        case .ribbitLow: fire("ribbit", 0.65 * 0.8 * factor, rate: 0.74)
        case .coin: fire("coin", 0.70 * factor, gap: 0.06)
        case .unlock: fire("unlock", 0.75 * factor, variants: false)
        case .combo(let step): fire("combo\(min(5, max(1, step)))", 0.70 * factor, variants: false)
        case .hint: fire("hint", 0.70 * factor, variants: false)
        case .win:
            fire("win", 0.85 * factor, variants: false)
            duck(0.4, seconds: 2.1)
        case .fail:
            fire("fail", 0.85 * factor, variants: false)
            duck(0.4, seconds: 2.1)
        }
    }

    @discardableResult
    private func fire(_ name: String, _ volume: Float, gap: TimeInterval = 0, key: String? = nil, variants: Bool = true,
                      rate: Float = 1) -> Bool {
        guard let audio = audio else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        let gapKey = key ?? name
        if gap > 0, let last = lastAt[gapKey], now - last < gap { return false }
        lastAt[gapKey] = now
        var file = name
        if variants, let count = SoundName.variants[name] {
            // Variant 0 is the plain file, 1...count the numbered ones; the plain file equals variant 1, so skip it.
            var index = Int.random(in: 1...count)
            if index == lastVariant[name] { index = index % count + 1 }
            lastVariant[name] = index
            file = "\(name)_\(index)"
        }
        audio.play(SoundName(file), volume: volume, rate: rate)
        return true
    }

    /// Music 6 dB down while frogs eat, 8 dB under the win sting (audio.js `duck`).
    private func duck(_ factor: Float, seconds: TimeInterval) {
        guard let audio = audio else { return }
        let base = PlaySoundPlayer.normalMusic ?? audio.musicVolume
        PlaySoundPlayer.normalMusic = base
        audio.musicVolume = base * factor
        duckTask?.cancel()
        // Holds `audio`, not `self`: the level may be gone before the music comes back.
        duckTask = Task { @MainActor [weak audio] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            audio?.musicVolume = base
        }
    }
}

/// Haptics of the play field, through the kit's `Haptics` (which respects the player's switch).
@MainActor
struct PlayHaptics {
    weak var haptics: Haptics?

    func fire(_ kind: PlayHaptic) {
        guard let haptics = haptics else { return }
        switch kind {
        case .light: haptics.tap()
        case .soft: haptics.brush()
        case .medium: haptics.thump()
        case .rigid: haptics.knock()
        case .error: haptics.mistake()
        case .success: haptics.success()
        }
    }
}
