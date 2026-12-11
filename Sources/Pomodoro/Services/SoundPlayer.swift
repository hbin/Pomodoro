import AVFoundation
import Foundation
import PomodoroCore

/// The single preview channel. Replacing it lets a test observe whether a
/// preview step actually started without depending on audio hardware.
protocol SoundPreviewChannel: AnyObject, Sendable {
    @discardableResult
    func play(data: Data, volume: Float) -> Bool
    func stop()
}

final class AVAudioPreviewChannel: SoundPreviewChannel, @unchecked Sendable {
    private var player: AVAudioPlayer?

    func play(data: Data, volume: Float) -> Bool {
        stop()
        guard let player = try? AVAudioPlayer(data: data) else { return false }
        self.player = player
        player.volume = volume
        player.prepareToPlay()
        return player.play()
    }

    func stop() {
        player?.stop()
        player = nil
    }
}

/// Schedules the delayed second half of an alternating preview. The default
/// runs on the sound queue; a test can drive the action by hand instead.
protocol SoundPreviewScheduling: Sendable {
    func schedule(after delay: TimeInterval, _ action: @escaping @Sendable () -> Void)
}

struct DispatchSoundPreviewScheduler: SoundPreviewScheduling {
    let queue: DispatchQueue

    func schedule(after delay: TimeInterval, _ action: @escaping @Sendable () -> Void) {
        queue.asyncAfter(deadline: .now() + delay, execute: action)
    }
}

final class SoundPlayer: @unchecked Sendable {
    /// Length of the synthesized focus-completion chime. The auto-start wait
    /// is `min(chime + buffer, cap)`, so a longer recorded chime is capped
    /// instead of delaying the next interval for its full length.
    static let focusChimeDuration: TimeInterval = 0.98

    /// Length of the synthesized break-completion chime.
    static let breakChimeDuration: TimeInterval = 0.94

    /// Length of the chime that will actually play for a selection and phase.
    /// A missing recording resolves to the synthesized chime, so its duration
    /// is the synthesized one.
    func chimeDuration(for phase: Phase, sound: ChimeSound) -> TimeInterval {
        let isBreak = phase.isBreak
        switch resolvedChimeSound(sound) {
        case .none:
            return 0
        case .synthetic, .wood:
            return isBreak ? Self.breakChimeDuration : Self.focusChimeDuration
        case .clockAlarm:
            if let data = chimeDataProvider(.clockAlarm, isBreak),
               let duration = Self.wavDuration(data) {
                return duration
            }
            return isBreak ? Self.breakChimeDuration : Self.focusChimeDuration
        }
    }

    private static func wavDuration(_ data: Data) -> TimeInterval? {
        guard data.count >= 44,
              data[0..<4].elementsEqual(Array("RIFF".utf8)),
              data[8..<12].elementsEqual(Array("WAVE".utf8)) else {
            return nil
        }
        let byteRate = uint32LE(data, at: 28)
        let dataSize = uint32LE(data, at: 40)
        guard byteRate > 0 else { return nil }
        return TimeInterval(dataSize) / TimeInterval(byteRate)
    }

    private static func uint32LE(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return UInt32(data[base])
            | UInt32(data[base + 1]) << 8
            | UInt32(data[base + 2]) << 16
            | UInt32(data[base + 3]) << 24
    }

    /// Tick voices that can actually play in this build. The Pixabay recording
    /// is only listed when both of its WAV files are inside the app bundle.
    static var availableTickSounds: [TickSound] {
        TickSound.allCases.filter(Self.isTickSoundPlayable)
    }

    /// Chime voices that can actually play in this build. The alarm recording
    /// is only listed when both of its WAV files are inside the app bundle.
    static var availableChimeSounds: [ChimeSound] {
        ChimeSound.allCases.filter(Self.isChimeSoundPlayable)
    }

    /// The Pixabay clock recording ships as an optional resource directory. It
    /// is available only when both alternating excerpts are present.
    static var isPixabayClockAvailable: Bool {
        pixabayClockURL(for: "tick-a") != nil && pixabayClockURL(for: "tick-b") != nil
    }

    /// The Pixabay alarm ships as an optional resource directory. It is
    /// available only when both the focus and break excerpts are present.
    static var isClockAlarmAvailable: Bool {
        pixabayChimeURL(for: "chime-focus") != nil
            && pixabayChimeURL(for: "chime-break") != nil
    }

    // MARK: - Voice parameters

    private struct TickTimbre {
        let duration: TimeInterval
        let partials: [(frequency: Double, gain: Double, phase: Double)]
        let attack: Double
        let decay: Double
        let noiseGain: Double
        let noiseDecay: Double
        let amplitude: Double
    }

    private struct ChimeTimbre {
        let partials: [(ratio: Double, gain: Double, phase: Double)]
        let attack: Double
        let decay: Double
        let noiseGain: Double
    }

    private struct ChimeNote {
        let start: Double
        let frequency: Double
        let duration: Double
        let gain: Double
    }

    private struct ChimeEvent {
        let notes: [ChimeNote]
        let amplitude: Double
    }

    private struct ChimeVoice {
        let timbre: ChimeTimbre
        let focus: ChimeEvent
        let breakTime: ChimeEvent
    }

    // MARK: - Playback state

    private struct TickVoices {
        var a: AVAudioPlayer?
        var b: AVAudioPlayer?
    }

    private struct ChimePlayers {
        var focus: AVAudioPlayer?
        var breakTime: AVAudioPlayer?
    }

    private let queue: DispatchQueue
    private let previewChannel: any SoundPreviewChannel
    private let previewScheduler: any SoundPreviewScheduling
    private let previewDelay: TimeInterval
    private let availableTickVoices: [TickSound]
    private let availableChimeVoices: [ChimeSound]
    private let tickDataProvider: @Sendable (TickSound, Bool) -> Data?
    private let chimeDataProvider: @Sendable (ChimeSound, Bool) -> Data?
    /// Reports each tick that the timer decided to play. Tests use it to
    /// observe tick timing without audio hardware; production leaves it nil.
    private let onTickPlayed: (@Sendable () -> Void)?
    private let stateLock = NSLock()
    private var tickVoices: [TickSound: TickVoices] = [:]
    private var chimePlayers: [ChimeSound: ChimePlayers] = [:]
    private var chimeDataCache: [ChimeSound: (focus: Data, breakTime: Data)] = [:]
    private var previewToken: UInt64 = 0
    private var isTickPending = false
    private var tickIsB = false
    private var generation: UInt64 = 0

    init(
        previewChannel: any SoundPreviewChannel = AVAudioPreviewChannel(),
        previewScheduler: (any SoundPreviewScheduling)? = nil,
        previewDelay: TimeInterval = 0.5,
        availableTickVoices: [TickSound] = SoundPlayer.availableTickSounds,
        availableChimeVoices: [ChimeSound] = SoundPlayer.availableChimeSounds,
        tickData: @escaping @Sendable (TickSound, Bool) -> Data? = {
            SoundPlayer.tickData(for: $0, isB: $1)
        },
        chimeData: @escaping @Sendable (ChimeSound, Bool) -> Data? = {
            SoundPlayer.chimeData(for: $0, isBreak: $1)
        },
        onTickPlayed: (@Sendable () -> Void)? = nil
    ) {
        let queue = DispatchQueue(
            label: "com.hb.pomodoro.sound",
            qos: .userInitiated
        )
        self.queue = queue
        self.previewChannel = previewChannel
        self.previewScheduler = previewScheduler ?? DispatchSoundPreviewScheduler(queue: queue)
        self.previewDelay = previewDelay
        self.availableTickVoices = availableTickVoices
        self.availableChimeVoices = availableChimeVoices
        self.tickDataProvider = tickData
        self.chimeDataProvider = chimeData
        self.onTickPlayed = onTickPlayed
    }

    // MARK: - Chime

    func playChime(for phase: Phase, sound: ChimeSound) {
        guard sound != .none else { return }
        stateLock.lock()
        let requestGeneration = generation
        stateLock.unlock()

        let isBreak = phase.isBreak
        queue.async { [weak self] in
            guard let self, self.isCurrent(requestGeneration) else { return }
            // A real completion chime takes the whole preview channel, so a
            // delayed alternating tick (B) must be invalidated too.
            self.takePreviewChannel()
            self.stopChimePlayback()

            let resolved = self.resolvedChimeSound(sound)
            guard let data = self.chimeData(for: resolved) else { return }
            if self.chimePlayers[resolved] == nil {
                self.chimePlayers[resolved] = ChimePlayers()
            }
            let player: AVAudioPlayer?
            if isBreak {
                if self.chimePlayers[resolved]?.breakTime == nil {
                    self.chimePlayers[resolved]?.breakTime = try? AVAudioPlayer(data: data.breakTime)
                }
                player = self.chimePlayers[resolved]?.breakTime
            } else {
                if self.chimePlayers[resolved]?.focus == nil {
                    self.chimePlayers[resolved]?.focus = try? AVAudioPlayer(data: data.focus)
                }
                player = self.chimePlayers[resolved]?.focus
            }

            guard let player else {
                self.chimePlayers[resolved] = nil
                return
            }
            player.currentTime = 0
            player.volume = Self.chimeVolume(for: resolved)
            player.prepareToPlay()
            if !player.play() {
                self.chimePlayers[resolved] = nil
            }
        }
    }

    private func chimeData(for sound: ChimeSound) -> (focus: Data, breakTime: Data)? {
        if let cached = chimeDataCache[sound] {
            return cached
        }
        guard let focus = chimeDataProvider(sound, false),
              let breakTime = chimeDataProvider(sound, true) else {
            return nil
        }
        let data = (focus: focus, breakTime: breakTime)
        chimeDataCache[sound] = data
        return data
    }

    // MARK: - Tick

    func playTick(sound: TickSound) {
        guard sound != .none else { return }
        onTickPlayed?()
        stateLock.lock()
        guard !isTickPending else {
            stateLock.unlock()
            return
        }
        isTickPending = true
        let requestGeneration = generation
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            defer { self.finishTickRequest() }
            guard self.isCurrent(requestGeneration) else { return }
            self.playTickNow(sound)
        }
    }

    private func playTickNow(_ requested: TickSound) {
        let sound = resolvedTickSound(requested)
        let hasSecondVoice = Self.hasSecondTickVoice(sound)
        if playTickVoice(sound, isB: sound == requested && hasSecondVoice && tickIsB) {
            if sound == requested, hasSecondVoice {
                tickIsB.toggle()
            }
            return
        }

        tickVoices[sound] = nil
        guard sound != .synthetic else { return }
        // A failed voice falls back to the original synthesized tick so a tick
        // never goes silent or crashes.
        if !playTickVoice(.synthetic, isB: false) {
            tickVoices[.synthetic] = nil
        }
    }

    private func playTickVoice(_ sound: TickSound, isB: Bool) -> Bool {
        var voices = tickVoices[sound] ?? TickVoices()
        if voices.a == nil {
            voices.a = tickPlayer(for: sound, isB: false)
        }
        if Self.hasSecondTickVoice(sound), voices.b == nil {
            voices.b = tickPlayer(for: sound, isB: true)
        }
        tickVoices[sound] = voices

        voices.a?.stop()
        voices.b?.stop()
        guard let player = isB ? voices.b : voices.a else { return false }
        player.currentTime = 0
        player.volume = 0.32
        player.prepareToPlay()
        return player.play()
    }

    // MARK: - Preview

    func previewTick(_ sound: TickSound) {
        guard sound != .none else { return }
        let token = nextPreviewToken()
        stateLock.lock()
        let requestGeneration = generation
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            guard self.isPreviewCurrent(token: token, generation: requestGeneration) else { return }
            self.previewChannel.stop()
            let resolved = self.resolvedTickSound(sound)
            guard let data = self.tickDataProvider(resolved, false) else { return }
            if !self.previewChannel.play(data: data, volume: 0.32) { return }

            guard Self.hasSecondTickVoice(resolved) else { return }
            // Let the alternating voice land like a wall clock: A, then B half
            // a second later. A newer preview, a real chime, closing Settings
            // or a generation bump drops it.
            self.previewScheduler.schedule(after: self.previewDelay) { [weak self] in
                guard let self else { return }
                guard self.isPreviewCurrent(token: token, generation: requestGeneration) else { return }
                guard let second = self.tickDataProvider(resolved, true) else { return }
                _ = self.previewChannel.play(data: second, volume: 0.32)
            }
        }
    }

    func previewChime(_ sound: ChimeSound) {
        guard sound != .none else { return }
        let token = nextPreviewToken()
        stateLock.lock()
        let requestGeneration = generation
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            guard self.isPreviewCurrent(token: token, generation: requestGeneration) else { return }
            self.previewChannel.stop()
            let resolved = Self.resolvedChimeSound(sound)
            // Preview the focus-completion version; the break version is the
            // same excerpt at the break level and does not need a second
            // audition.
            guard let data = Self.chimeData(for: resolved, isBreak: false) else { return }
            _ = self.previewChannel.play(
                data: data,
                volume: Self.chimeVolume(for: resolved)
            )
        }
    }

    func stopPreview() {
        _ = nextPreviewToken()
        queue.async { [weak self] in
            self?.previewChannel.stop()
        }
    }

    /// A real chime takes the whole preview channel: stop what is playing and
    /// invalidate any delayed continuation (the alternating tick's B).
    private func takePreviewChannel() {
        _ = nextPreviewToken()
        previewChannel.stop()
    }

    private func stopPreviewOnQueue() {
        previewChannel.stop()
    }

    private func nextPreviewToken() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        previewToken &+= 1
        return previewToken
    }

    private func isPreviewCurrent(token: UInt64, generation requestGeneration: UInt64) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return token == previewToken && requestGeneration == generation
    }

    // MARK: - Sleep and wake

    func prepareForSleep() {
        stateLock.lock()
        generation &+= 1
        stateLock.unlock()

        queue.async { [weak self] in
            self?.stopPlayers()
        }
    }

    func resumeAfterWake() {
        stateLock.lock()
        generation &+= 1
        stateLock.unlock()

        queue.async { [weak self] in
            self?.stopPlayers()
        }
    }

    private func isCurrent(_ requestGeneration: UInt64) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return requestGeneration == generation
    }

    private func finishTickRequest() {
        stateLock.lock()
        isTickPending = false
        stateLock.unlock()
    }

    private func stopPlayers() {
        for voices in tickVoices.values {
            voices.a?.stop()
            voices.b?.stop()
        }
        tickVoices.removeAll()
        clearChimePlayers()
        stopPreviewOnQueue()
    }

    private func stopChimePlayback() {
        for players in chimePlayers.values {
            players.focus?.stop()
            players.breakTime?.stop()
        }
    }

    private func clearChimePlayers() {
        stopChimePlayback()
        chimePlayers.removeAll()
    }

    // MARK: - Voice catalog

    private static func tickTimbre(for sound: TickSound, isB: Bool) -> TickTimbre? {
        switch sound {
        case .none:
            return nil
        case .synthetic:
            return TickTimbre(
                duration: 0.055,
                partials: [(1650.0, 0.60, 0.0), (2450.0, 0.25, 0.0)],
                attack: 0,
                decay: 78.0,
                noiseGain: 0.18,
                noiseDecay: 78.0,
                amplitude: 0.20
            )
        case .wood:
            return TickTimbre(
                duration: 0.055,
                partials: [(784.0, 1.00, 0.0), (1819.0, 0.24, 0.20), (2909.0, 0.07, 0.50)],
                attack: 0.0015,
                decay: 220.0,
                noiseGain: 0.05,
                noiseDecay: 220.0,
                amplitude: 0.3061
            )
        case .pixabayClock:
            return nil
        }
    }

    private static func chimeVoice(for sound: ChimeSound) -> ChimeVoice? {
        switch sound {
        case .none:
            return nil
        case .synthetic:
            return ChimeVoice(
                timbre: ChimeTimbre(
                    partials: [(1.0, 1.0, 0.0), (2.0, 0.18, 0.12), (3.01, 0.07, 0.30), (4.17, 0.025, 0.0)],
                    attack: 0.006,
                    decay: 5.2,
                    noiseGain: 0
                ),
                focus: ChimeEvent(
                    notes: [
                        ChimeNote(start: 0.0, frequency: 587.33, duration: 0.58, gain: 0.9),
                        ChimeNote(start: 0.26, frequency: 880.0, duration: 0.66, gain: 0.8)
                    ],
                    amplitude: 0.32
                ),
                breakTime: ChimeEvent(
                    notes: [
                        ChimeNote(start: 0.0, frequency: 880.0, duration: 0.52, gain: 0.72),
                        ChimeNote(start: 0.26, frequency: 587.33, duration: 0.64, gain: 0.66)
                    ],
                    amplitude: 0.30
                )
            )
        case .wood:
            return ChimeVoice(
                timbre: ChimeTimbre(
                    partials: [(1.0, 1.0, 0.0), (2.0, 0.06, 0.10), (3.01, 0.26, 0.25), (4.17, 0.08, 0.0)],
                    attack: 0.004,
                    decay: 7.2,
                    noiseGain: 0
                ),
                focus: ChimeEvent(
                    notes: [
                        ChimeNote(start: 0.0, frequency: 392.00, duration: 0.42, gain: 1.0),
                        ChimeNote(start: 0.24, frequency: 587.33, duration: 0.48, gain: 0.85)
                    ],
                    amplitude: 0.234
                ),
                breakTime: ChimeEvent(
                    notes: [
                        ChimeNote(start: 0.0, frequency: 587.33, duration: 0.40, gain: 0.9),
                        ChimeNote(start: 0.24, frequency: 392.00, duration: 0.46, gain: 0.8)
                    ],
                    amplitude: 0.234
                )
            )
        case .clockAlarm:
            return nil
        }
    }

    private static func chimeVolume(for sound: ChimeSound) -> Float {
        sound == .wood ? 0.90 : 0.72
    }

    private static func hasSecondTickVoice(_ sound: TickSound) -> Bool {
        sound == .pixabayClock
    }

    private static func isTickSoundPlayable(_ sound: TickSound) -> Bool {
        sound != .pixabayClock || isPixabayClockAvailable
    }

    private static func isChimeSoundPlayable(_ sound: ChimeSound) -> Bool {
        sound != .clockAlarm || isClockAlarmAvailable
    }

    /// The tick voice that actually plays for a stored selection. A missing
    /// recording falls back to the synthesized tick instead of going silent.
    static func resolvedTickSound(_ sound: TickSound) -> TickSound {
        resolve(sound, available: availableTickSounds, fallback: .synthetic)
    }

    /// The chime voice that actually plays for a stored selection. A missing
    /// alarm falls back to the synthesized chime instead of going silent.
    static func resolvedChimeSound(_ sound: ChimeSound) -> ChimeSound {
        resolve(sound, available: availableChimeSounds, fallback: .synthetic)
    }

    private func resolvedTickSound(_ sound: TickSound) -> TickSound {
        Self.resolve(sound, available: availableTickVoices, fallback: .synthetic)
    }

    private func resolvedChimeSound(_ sound: ChimeSound) -> ChimeSound {
        Self.resolve(sound, available: availableChimeVoices, fallback: .synthetic)
    }

    private static func resolve<Sound: Equatable>(
        _ sound: Sound,
        available: [Sound],
        fallback: Sound
    ) -> Sound {
        available.contains(sound) ? sound : fallback
    }

    private static func pixabayClockURL(for name: String) -> URL? {
        Bundle.main.url(
            forResource: name,
            withExtension: "wav",
            subdirectory: "Sounds/PixabayClock"
        )
    }

    private static func pixabayChimeURL(for name: String) -> URL? {
        Bundle.main.url(
            forResource: name,
            withExtension: "wav",
            subdirectory: "Sounds/PixabayChime"
        )
    }

    private func tickPlayer(for sound: TickSound, isB: Bool) -> AVAudioPlayer? {
        guard let data = tickDataProvider(sound, isB) else { return nil }
        return try? AVAudioPlayer(data: data)
    }

    /// The WAV data for one tick voice. `.pixabayClock` is loaded from the app
    /// bundle and returns `nil` when a resource is missing, which makes both
    /// playback and preview fall back to the synthesized tick.
    static func tickData(for sound: TickSound, isB: Bool = false, sampleRate: Double = 44_100) -> Data? {
        if sound == .pixabayClock {
            let name = isB ? "tick-b" : "tick-a"
            guard let url = pixabayClockURL(for: name) else { return nil }
            return try? Data(contentsOf: url)
        }
        guard let timbre = tickTimbre(for: sound, isB: isB) else { return nil }
        return makeTickData(timbre: timbre, sampleRate: sampleRate)
    }

    /// The WAV data for one chime voice and completion phase. `.clockAlarm` is
    /// loaded from the app bundle; every other chime is synthesized. Returns
    /// `nil` only when a bundled alarm file is missing.
    static func chimeData(for sound: ChimeSound, isBreak: Bool, sampleRate: Double = 44_100) -> Data? {
        if sound == .clockAlarm {
            let name = isBreak ? "chime-break" : "chime-focus"
            guard let url = pixabayChimeURL(for: name) else { return nil }
            return try? Data(contentsOf: url)
        }
        guard let voice = chimeVoice(for: sound) else { return nil }
        let event = isBreak ? voice.breakTime : voice.focus
        let duration = isBreak ? breakChimeDuration : focusChimeDuration
        let frameCount = Int(duration * sampleRate)
        var samples = [Float](repeating: 0, count: frameCount)
        var generator = SystemRandomNumberGenerator()

        for index in 0..<frameCount {
            let time = Double(index) / sampleRate
            var value = 0.0
            for note in event.notes {
                let local = time - note.start
                guard local >= 0, local < note.duration else { continue }
                let attack = min(1.0, local / voice.timbre.attack)
                let decay = exp(-voice.timbre.decay * local)
                let release = local > note.duration - 0.06
                    ? max(0, (note.duration - local) / 0.06)
                    : 1.0
                let envelope = attack * decay * release * note.gain
                let phase = 2 * Double.pi * note.frequency * local
                var body = 0.0
                for partial in voice.timbre.partials {
                    body += partial.gain * sin(phase * partial.ratio + partial.phase)
                }
                if voice.timbre.noiseGain > 0 {
                    body += voice.timbre.noiseGain
                        * Double.random(in: -1...1, using: &generator)
                        * exp(-70.0 * local)
                }
                value += body * envelope
            }
            samples[index] = Float(value * event.amplitude)
        }
        return makeWAVData(samples: samples, sampleRate: Int(sampleRate))
    }

    private static func makeTickData(timbre: TickTimbre, sampleRate: Double) -> Data {
        let frameCount = Int(timbre.duration * sampleRate)
        var samples = [Float](repeating: 0, count: frameCount)
        var generator = SystemRandomNumberGenerator()

        for index in 0..<frameCount {
            let time = Double(index) / sampleRate
            let attack = timbre.attack > 0 ? min(1.0, time / timbre.attack) : 1.0
            let envelope = attack * exp(-timbre.decay * time)
            var body = 0.0
            for partial in timbre.partials {
                body += partial.gain * sin(2 * Double.pi * partial.frequency * time + partial.phase)
            }
            if timbre.noiseGain > 0 {
                body += Double.random(in: -1...1, using: &generator)
                    * timbre.noiseGain
                    * exp(-timbre.noiseDecay * time)
            }
            samples[index] = Float(body * envelope * timbre.amplitude)
        }
        return makeWAVData(samples: samples, sampleRate: Int(sampleRate))
    }

    // MARK: - WAV

    private static func makeWAVData(samples: [Float], sampleRate: Int) -> Data {
        let bytesPerSample = 2
        let dataSize = samples.count * bytesPerSample
        var data = Data(capacity: 44 + dataSize)

        data.append(contentsOf: Array("RIFF".utf8))
        appendLE(UInt32(36 + dataSize), to: &data)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendLE(UInt32(16), to: &data)
        appendLE(UInt16(1), to: &data)
        appendLE(UInt16(1), to: &data)
        appendLE(UInt32(sampleRate), to: &data)
        appendLE(UInt32(sampleRate * bytesPerSample), to: &data)
        appendLE(UInt16(bytesPerSample), to: &data)
        appendLE(UInt16(16), to: &data)
        data.append(contentsOf: Array("data".utf8))
        appendLE(UInt32(dataSize), to: &data)

        for sample in samples {
            let clamped = min(max(sample, -1), 1)
            let value = Int16((clamped * Float(Int16.max)).rounded())
            appendLE(UInt16(bitPattern: value), to: &data)
        }

        return data
    }

    private static func appendLE(_ value: UInt16, to data: inout Data) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }

    private static func appendLE(_ value: UInt32, to data: inout Data) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }
}
