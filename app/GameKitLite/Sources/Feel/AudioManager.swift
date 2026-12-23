import AVFoundation
import Foundation

/// The sound names shared by all games. A game adds its own in an extension:
///     extension SoundName { static let slurpShort = SoundName("slurp_short") }
struct SoundName: Hashable {
    let file: String

    init(_ file: String) {
        self.file = file
    }

    static let button = SoundName("button")
    static let coin = SoundName("coin")
    static let win = SoundName("win")
    static let fail = SoundName("fail")
    static let star1 = SoundName("star1")
    static let star2 = SoundName("star2")
    static let star3 = SoundName("star3")
    static let unlock = SoundName("unlock")
    static let hint = SoundName("hint")
    static let popup = SoundName("popup")

    /// combo1 to combo5; higher combos keep the fifth sound.
    static func combo(_ step: Int) -> SoundName {
        return SoundName("combo\(min(5, max(1, step)))")
    }

    static let common: [SoundName] = [
        .button, .coin, .win, .fail, .star1, .star2, .star3, .unlock, .hint, .popup,
        .combo(1), .combo(2), .combo(3), .combo(4), .combo(5)
    ]
}

/// The players and the audio session. Everything in here runs on one serial queue, never on the main thread:
/// starting an AVAudioPlayer can block for some milliseconds, and iOS warns about it (R01 B-060).
private final class AudioPlayers: @unchecked Sendable {
    private let queue = DispatchQueue(label: "game.audio", qos: .userInitiated)
    private let voicesPerSound = 4
    /// A sound that had to wait longer (files still loading) would come too late: leave it out.
    private let longestWait: UInt64 = 200_000_000

    private var pools: [SoundName: [AVAudioPlayer]] = [:]
    private var nextVoice: [SoundName: Int] = [:]
    private var music: AVAudioPlayer?

    func load(sounds: [(SoundName, URL)], music musicURL: URL?, musicVolume: Float) {
        queue.async { [self] in
            activateSession()
            if let url = musicURL {
                music = try? AVAudioPlayer(contentsOf: url)
                music?.numberOfLoops = -1
                music?.volume = musicVolume
                music?.prepareToPlay()
            }
            for (sound, url) in sounds where pools[sound] == nil {
                var pool: [AVAudioPlayer] = []
                for _ in 0..<voicesPerSound {
                    if let player = try? AVAudioPlayer(contentsOf: url) {
                        player.enableRate = true
                        player.prepareToPlay()
                        pool.append(player)
                    }
                }
                pools[sound] = pool
            }
        }
    }

    func play(_ sound: SoundName, volume: Float, rate: Float) {
        let asked = DispatchTime.now().uptimeNanoseconds
        queue.async { [self] in
            guard DispatchTime.now().uptimeNanoseconds - asked < longestWait else { return }
            guard let pool = pools[sound], !pool.isEmpty else { return }
            let index = (nextVoice[sound] ?? 0) % pool.count
            nextVoice[sound] = index + 1
            let player = pool[index]
            player.volume = volume
            player.rate = rate
            player.currentTime = 0
            player.play()
        }
    }

    func stopSounds() {
        queue.async { [self] in
            pools.values.forEach { pool in pool.forEach { if $0.isPlaying { $0.stop() } } }
        }
    }

    func setMusicVolume(_ volume: Float) {
        queue.async { [self] in music?.volume = volume }
    }

    /// The music runs when the game wants it and the player has no music of their own.
    func setMusic(on isWanted: Bool, activate: Bool = false) {
        queue.async { [self] in
            if activate { activateSession() }
            guard let music = music else { return }
            if isWanted, !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint {
                if !music.isPlaying { music.play() }
            } else {
                music.pause()
            }
        }
    }

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [])
        try? session.setActive(true, options: [])
    }
}

/// Sounds and music. The "ambient" session respects the silent switch and lets the player's own music go on.
@MainActor
final class AudioManager {
    private let extensions = ["m4a", "caf", "wav", "mp3"]
    private let players = AudioPlayers()
    private var isMusicOn = true
    private var isSoundOn = true
    private var isSuspended = false
    private var interruptionObserver: NSObjectProtocol?

    var musicVolume: Float = 0.45 {
        didSet { players.setMusicVolume(musicVolume) }
    }

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let isOver = raw == AVAudioSession.InterruptionType.ended.rawValue
            Task { @MainActor [weak self] in
                if isOver { self?.updateMusic() }
            }
        }
    }

    /// Call once at launch with the game's own sounds added to the common ones. Loads in the background.
    func prepare(sounds: [SoundName], musicFile: String? = "music_loop") {
        let files = (SoundName.common + sounds).compactMap { sound in fileURL(sound.file).map { (sound, $0) } }
        players.load(sounds: files, music: musicFile.flatMap { fileURL($0) }, musicVolume: musicVolume)
        updateMusic()
    }

    func apply(musicOn: Bool, soundOn: Bool) {
        isMusicOn = musicOn
        isSoundOn = soundOn
        if !soundOn { players.stopSounds() }
        updateMusic()
    }

    /// `rate` changes speed and pitch: 0.74 is a low ribbit.
    func play(_ sound: SoundName, volume: Float = 1, rate: Float = 1) {
        guard isSoundOn, !isSuspended else { return }
        players.play(sound, volume: volume, rate: rate)
    }

    /// While an ad is on screen or the app is in the background.
    func suspend() {
        isSuspended = true
        updateMusic()
        players.stopSounds()
    }

    func resume() {
        isSuspended = false
        players.setMusic(on: isMusicOn, activate: true)
    }

    // MARK: Private

    private func updateMusic() {
        players.setMusic(on: isMusicOn && !isSuspended)
    }

    private func fileURL(_ name: String) -> URL? {
        for ext in extensions {
            if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "audio") { return url }
        }
        return nil
    }
}
