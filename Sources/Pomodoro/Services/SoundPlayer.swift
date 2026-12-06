import AVFoundation
import Foundation
import PomodoroCore

final class SoundPlayer: @unchecked Sendable {
    /// Length of the focus-completion chime. TimerModel waits for this before
    /// auto-starting a break so the break does not begin under the chime.
    static let focusChimeDuration: TimeInterval = 0.98

    /// Length of the break-completion chime. TimerModel waits for this before
    /// auto-starting the next focus.
    static let breakChimeDuration: TimeInterval = 0.94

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

    private let queue = DispatchQueue(
        label: "com.hb.pomodoro.sound",
        qos: .userInitiated
    )
    private let stateLock = NSLock()
    private var tickVoices: [TickSound: TickVoices] = [:]
    private var chimePlayers: [ChimeSound: ChimePlayers] = [:]
    private var chimeDataCache: [ChimeSound: (focus: Data, breakTime: Data)] = [:]
    private var previewPlayer: AVAudioPlayer?
    private var previewToken: UInt64 = 0
    private var isTickPending = false
    private var tickIsB = false
    private var generation: UInt64 = 0

    // MARK: - Chime

    func playChime(for phase: Phase, sound: ChimeSound) {
        stateLock.lock()
        let requestGeneration = generation
        stateLock.unlock()

        let isBreak = phase.isBreak
        queue.async { [weak self] in
            guard let self, self.isCurrent(requestGeneration) else { return }
            // A real completion chime takes the channel from a preview.
            self.stopPreviewOnQueue()
            self.stopChimePlayback()

            let resolved = Self.resolvedChimeSound(sound)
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
        guard let focus = Self.chimeData(for: sound, isBreak: false),
              let breakTime = Self.chimeData(for: sound, isBreak: true) else {
            return nil
        }
        let data = (focus: focus, breakTime: breakTime)
        chimeDataCache[sound] = data
        return data
    }

    // MARK: - Tick

    func playTick(sound: TickSound) {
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
        let sound = Self.resolvedTickSound(requested)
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
            voices.a = Self.tickPlayer(for: sound, isB: false)
        }
        if Self.hasSecondTickVoice(sound), voices.b == nil {
            voices.b = Self.tickPlayer(for: sound, isB: true)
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
        let token = nextPreviewToken()
        stateLock.lock()
        let requestGeneration = generation
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            guard self.isPreviewCurrent(token: token, generation: requestGeneration) else { return }
            self.stopPreviewOnQueue()
            let resolved = Self.resolvedTickSound(sound)
            guard let data = Self.tickData(for: resolved) else { return }
            if !self.playPreviewData(data) { return }

            guard Self.hasSecondTickVoice(resolved) else { return }
            // Let the alternating voice land like a wall clock: A, then B half
            // a second later. A newer preview or a generation bump drops it.
            self.queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                guard self.isPreviewCurrent(token: token, generation: requestGeneration) else { return }
                guard let second = Self.tickData(for: resolved, isB: true) else { return }
                _ = self.playPreviewData(second)
            }
        }
    }

    func previewChime(_ sound: ChimeSound) {
        let token = nextPreviewToken()
        stateLock.lock()
        let requestGeneration = generation
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            guard self.isPreviewCurrent(token: token, generation: requestGeneration) else { return }
            self.stopPreviewOnQueue()
            let resolved = Self.resolvedChimeSound(sound)
            // Preview the focus-completion version; the break version is the
            // same excerpt at the break level and does not need a second
            // audition.
            guard let data = Self.chimeData(for: resolved, isBreak: false) else { return }
            _ = self.playPreviewData(data, volume: Self.chimeVolume(for: resolved))
        }
    }

    func stopPreview() {
        _ = nextPreviewToken()
        queue.async { [weak self] in
            self?.stopPreviewOnQueue()
        }
    }

    private func playPreviewData(_ data: Data, volume: Float = 0.32) -> Bool {
        previewPlayer?.stop()
        guard let player = try? AVAudioPlayer(data: data) else {
            previewPlayer = nil
            return false
        }
        previewPlayer = player
        player.volume = volume
        player.prepareToPlay()
        return player.play()
    }

    private func stopPreviewOnQueue() {
        previewPlayer?.stop()
        previewPlayer = nil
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
        isTickSoundPlayable(sound) ? sound : .synthetic
    }

    /// The chime voice that actually plays for a stored selection. A missing
    /// alarm falls back to the synthesized chime instead of going silent.
    static func resolvedChimeSound(_ sound: ChimeSound) -> ChimeSound {
        isChimeSoundPlayable(sound) ? sound : .synthetic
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

    private static func tickPlayer(for sound: TickSound, isB: Bool) -> AVAudioPlayer? {
        guard let data = tickData(for: sound, isB: isB) else { return nil }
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
