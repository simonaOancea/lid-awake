import AppKit
import LidAwakeCore

/// The three sounds as samples, generated in code: the project ships no audio
/// files. Spec 5.3.
enum Tones {
    static let sampleRate = 44_100.0

    static func samples(for sound: Sound) -> [Float] {
        switch sound {
        case .tick:
            // Soft: quiet, short, and fading from its first moment.
            return tone(from: 1_000, to: 1_000, seconds: 0.04, amplitude: 0.2, decay: 90)
        case .finished:
            return tone(from: 880, to: 523, seconds: 0.4, amplitude: 0.35)
        case .stop:
            // Sharper: higher, louder, with an overtone, three times.
            let beep = tone(from: 1_568, to: 1_568, seconds: 0.11, amplitude: 0.5, overtone: 0.3)
            let gap = [Float](repeating: 0, count: Int(0.09 * sampleRate))
            return beep + gap + beep + gap + beep
        }
    }

    /// A sine that glides from one pitch to another, with short ramps at both
    /// ends so that it starts and stops without a click.
    static func tone(from start: Double, to end: Double, seconds: Double, amplitude: Double,
                     decay: Double = 0, overtone: Double = 0) -> [Float] {
        let count = Int(seconds * sampleRate)
        let ramp = min(Int(0.005 * sampleRate), count / 2)
        var phase = 0.0
        var samples = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let progress = Double(index) / Double(max(count - 1, 1))
            phase += 2 * Double.pi * (start + (end - start) * progress) / sampleRate
            var value = sin(phase) + overtone * sin(3 * phase)
            value *= amplitude / (1 + overtone)
            value *= exp(-decay * Double(index) / sampleRate)
            value *= min(1, Double(index) / Double(max(ramp, 1)), Double(count - 1 - index) / Double(max(ramp, 1)))
            samples[index] = Float(value)
        }
        return samples
    }

    /// The samples as a 16-bit mono WAV file in memory.
    static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func append<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let dataBytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + dataBytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))                    // size of the format block
        append(UInt16(1))                     // plain PCM
        append(UInt16(1))                     // one channel
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)        // bytes per second
        append(UInt16(2))                     // bytes per sample
        append(UInt16(16))                    // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(dataBytes)
        for sample in samples {
            append(Int16(max(-1, min(1, sample)) * Float(Int16.max)))
        }
        return data
    }
}

protocol SoundPlaying: AnyObject {
    func play(_ sound: Sound)
}

/// Plays through the current output device at the current volume, and changes
/// neither. A muted Mac stays silent.
final class SystemSounds: SoundPlaying {
    private var players: [Sound: NSSound] = [:]

    init() {
        for sound in Sound.allCases {
            players[sound] = NSSound(data: Tones.wav(Tones.samples(for: sound)))
        }
    }

    func play(_ sound: Sound) {
        guard let player = players[sound] else { return }
        player.stop()
        player.play()
    }
}
