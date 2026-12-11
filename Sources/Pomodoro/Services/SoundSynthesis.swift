import Foundation
import PomodoroCore

/// The synthesized tick and chime voices, plus the WAV encoding they share.
/// Kept apart from `SoundPlayer`, which owns playback, preview, and bundle
/// resource resolution.
enum SoundSynthesis {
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

    // MARK: - Rendering

    /// The synthesized tick for a voice. `.none` and `.pixabayClock` have no
    /// synthesized timbre and return `nil`.
    static func tickData(
        for sound: TickSound,
        isB: Bool,
        sampleRate: Double
    ) -> Data? {
        guard let timbre = tickTimbre(for: sound, isB: isB) else { return nil }
        return makeTickData(timbre: timbre, sampleRate: sampleRate)
    }

    /// The synthesized chime for one completion phase. `.none` and
    /// `.clockAlarm` have no synthesized voice and return `nil`.
    static func chimeData(
        for sound: ChimeSound,
        isBreak: Bool,
        duration: TimeInterval,
        sampleRate: Double
    ) -> Data? {
        guard let voice = chimeVoice(for: sound) else { return nil }
        return makeChimeData(
            voice: voice,
            event: isBreak ? voice.breakTime : voice.focus,
            duration: duration,
            sampleRate: sampleRate
        )
    }

    /// Duration of a PCM WAV, read from its header.
    static func wavDuration(_ data: Data) -> TimeInterval? {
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

    private static func makeChimeData(
        voice: ChimeVoice,
        event: ChimeEvent,
        duration: TimeInterval,
        sampleRate: Double
    ) -> Data {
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
