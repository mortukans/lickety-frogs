import AVFoundation
import Foundation
import os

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

/// The sounds, the music and the audio session. Everything in here runs on one serial queue, never on the main thread
/// (R01 B-060).
/// Sounds: one engine that keeps running, with every file unpacked in memory. Starting an AVAudioPlayer opens a new
/// audio queue in iOS each time; with 25 sounds a second that made the whole phone stutter (R04).
private final class AudioPlayers: @unchecked Sendable {
    private struct Clip: Hashable {
        let sound: SoundName
        let rate: Float
    }

    private let queue = DispatchQueue(label: "game.audio", qos: .userInitiated)
    /// A sound that had to wait longer (files still loading) would come too late: leave it out.
    private let longestWait: UInt64 = 200_000_000

    private let engine = AVAudioEngine()
    private let voices = (0..<14).map { _ in AVAudioPlayerNode() }
    /// When each voice is done, in uptime nanoseconds.
    private var busyUntil = Array(repeating: UInt64(0), count: 14)
    private var isWired = false
    private var areVoicesOn = false
    private var isSuspended = false
    private var nextStart: UInt64 = 0
    private var clips: [Clip: AVAudioPCMBuffer] = [:]
    private var music: AVAudioPlayer?
    private var observer: NSObjectProtocol?

    init() {
        // Headphones in or out: iOS stops the engine. The next sound starts it again.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { self?.areVoicesOn = false }
        }
    }

    deinit {
        if let observer = observer { NotificationCenter.default.removeObserver(observer) }
    }

    func load(sounds: [(SoundName, URL)], music musicURL: URL?, musicVolume: Float) {
        queue.async { [self] in
            activateSession()
            if let url = musicURL {
                music = try? AVAudioPlayer(contentsOf: url)
                music?.numberOfLoops = -1
                music?.volume = musicVolume
                music?.prepareToPlay()
            }
            for (sound, url) in sounds where clips[Clip(sound: sound, rate: 1)] == nil {
                clips[Clip(sound: sound, rate: 1)] = AudioPlayers.read(url)
            }
            startEngine()
        }
    }

    func play(_ sound: SoundName, volume: Float, rate: Float) {
        let asked = DispatchTime.now().uptimeNanoseconds
        queue.async { [self] in
            let now = DispatchTime.now().uptimeNanoseconds
            guard now - asked < longestWait, !isSuspended, let buffer = buffer(sound, rate: rate) else { return }
            if !areVoicesOn || !engine.isRunning { startEngine() }
            guard areVoicesOn, engine.isRunning else { return }
            // A free voice, or the one that is nearly done.
            guard let index = busyUntil.indices.min(by: { busyUntil[$0] < busyUntil[$1] }) else { return }
            busyUntil[index] = now + UInt64(Double(buffer.frameLength) / buffer.format.sampleRate * 1_000_000_000)
            voices[index].volume = volume
            voices[index].scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-soundProbe") {
                var peak: Float = 0
                if let data = buffer.floatChannelData?[0] { for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) } }
                let text = "PLAY \(sound.file) voice \(index) volume \(volume) frames \(buffer.frameLength) clip peak \(peak) playing \(voices[index].isPlaying) time \(String(describing: voices[index].lastRenderTime?.sampleTime)) out \(engine.mainMixerNode.outputVolume)"
                Logger(subsystem: "lv.licketyfrogs.app", category: "probe").notice("\(text, privacy: .public)")
            }
            #endif
        }
    }

    func stopSounds() {
        queue.async { [self] in
            stopVoices()
        }
    }

    /// While an ad is on screen or the app is in the background the engine rests.
    func setSuspended(_ isSuspended: Bool) {
        queue.async { [self] in
            self.isSuspended = isSuspended
            if isSuspended {
                stopVoices()
                engine.pause()
            } else {
                nextStart = 0
                startEngine()
            }
        }
    }

    func setMusicVolume(_ volume: Float) {
        queue.async { [self] in
            if let music = music, music.volume != volume { music.volume = volume }
        }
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

    // MARK: On the queue

    /// Tries at most once a second: during a phone call iOS says no.
    private func startEngine() {
        let now = DispatchTime.now().uptimeNanoseconds
        guard !isSuspended, let format = clips.values.first?.format, now >= nextStart else { return }
        nextStart = now + 1_000_000_000
        if !isWired {
            for voice in voices {
                engine.attach(voice)
                engine.connect(voice, to: engine.mainMixerNode, format: format)
            }
            isWired = true
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-soundProbe") { listen() }
            #endif
        }
        if !engine.isRunning {
            engine.prepare()
            guard (try? engine.start()) != nil else { return }
        }
        for voice in voices {
            voice.stop()   // a voice that was playing when iOS stopped the engine does not play again without this
            voice.play()
        }
        busyUntil = Array(repeating: 0, count: busyUntil.count)
        areVoicesOn = true
    }

    #if DEBUG
    /// `-soundProbe`: writes how loud the engine's own output is, because nobody can hear a simulator in a test.
    private func listen() {
        let log = Logger(subsystem: "lv.licketyfrogs.app", category: "probe")
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 22_050, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData?[0] else { return }
            var peak: Float = 0
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
            log.notice("SOUND peak \(peak, privacy: .public)")
        }
    }
    #endif

    private func stopVoices() {
        guard areVoicesOn else { return }
        voices.forEach { $0.stop() }
        areVoicesOn = false
        nextStart = 0
        busyUntil = Array(repeating: 0, count: busyUntil.count)
    }

    private static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)

    /// The whole file as 44.1 kHz mono, the one format of all voices.
    private static func read(_ url: URL) -> AVAudioPCMBuffer? {
        guard let format = format, let file = try? AVAudioFile(forReading: url), file.length > 0,
              let raw = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: raw)) != nil else { return nil }
        if file.processingFormat == format { return raw }
        let room = AVAudioFrameCount(Double(raw.frameLength) * format.sampleRate / file.processingFormat.sampleRate) + 1024
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format),
              let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return nil }
        var isGiven = false
        var error: NSError?
        converter.convert(to: result, error: &error) { _, status in
            status.pointee = isGiven ? .endOfStream : .haveData
            isGiven = true
            return raw
        }
        return error == nil ? result : nil
    }

    /// The clip at another speed is made once and kept. Slower is also lower, as in the prototype.
    private func buffer(_ sound: SoundName, rate: Float) -> AVAudioPCMBuffer? {
        if let clip = clips[Clip(sound: sound, rate: rate)] { return clip }
        guard rate > 0.1, let plain = clips[Clip(sound: sound, rate: 1)], let from = plain.floatChannelData?[0] else { return nil }
        let last = Int(plain.frameLength) - 1
        let count = Int(Float(plain.frameLength) / rate)
        guard last > 0, count > 0, let made = AVAudioPCMBuffer(pcmFormat: plain.format, frameCapacity: AVAudioFrameCount(count)),
              let to = made.floatChannelData?[0] else { return nil }
        for i in 0..<count {
            let place = Double(i) * Double(rate)
            let k = min(last, Int(place)), part = Float(place - Double(k))
            to[i] = from[k] + (from[min(last, k + 1)] - from[k]) * part
        }
        made.frameLength = AVAudioFrameCount(count)
        clips[Clip(sound: sound, rate: rate)] = made
        return made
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
        players.setSuspended(true)
    }

    func resume() {
        isSuspended = false
        players.setMusic(on: isMusicOn, activate: true)
        players.setSuspended(false)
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
