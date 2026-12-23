import Foundation
import Testing
import LidAwakeCore
@testable import LidAwakeApp

/// How often the samples cross zero, per second.
private func crossings(_ samples: ArraySlice<Float>) -> Double {
    var count = 0
    var previous: Float = 0
    for sample in samples where sample != 0 {
        if previous != 0 && (sample > 0) != (previous > 0) { count += 1 }
        previous = sample
    }
    return Double(count) / (Double(samples.count) / Tones.sampleRate)
}

@Test(arguments: Sound.allCases)
func everySoundIsShortAndNeverClips(sound: Sound) {
    let samples = Tones.samples(for: sound)
    #expect(!samples.isEmpty)
    #expect(Double(samples.count) / Tones.sampleRate <= 1.0)
    #expect(samples.allSatisfy { abs($0) <= 1 })
    // No click: it starts and ends in silence.
    #expect(abs(samples.first ?? 1) < 0.01 && abs(samples.last ?? 1) < 0.01)
}

@Test func theTickIsTheQuietestAndTheStopTheLoudest() {
    func peak(_ sound: Sound) -> Float { Tones.samples(for: sound).map(abs).max() ?? 0 }
    #expect(peak(.tick) < peak(.finished))
    #expect(peak(.finished) < peak(.stop))
    #expect(peak(.tick) > 0.02)
}

@Test func theFinishedToneFalls() {
    let samples = Tones.samples(for: .finished)
    let quarter = samples.count / 4
    #expect(crossings(samples[..<quarter]) > crossings(samples[(samples.count - quarter)...]) * 1.2)
}

@Test func theStopSoundIsThreeBeeps() {
    let samples = Tones.samples(for: .stop)
    // Count the stretches of sound separated by at least 50 ms of silence.
    let quiet = Int(0.05 * Tones.sampleRate)
    var beeps = 0
    var silence = quiet
    for sample in samples {
        if abs(sample) > 0.01 {
            if silence >= quiet { beeps += 1 }
            silence = 0
        } else {
            silence += 1
        }
    }
    #expect(beeps == 3)
}

@Test func theWavHeaderDescribesTheSamples() {
    let samples: [Float] = [0, 0.5, -0.5, 1, -1, 2]
    let data = Tones.wav(samples)
    #expect(data.count == 44 + samples.count * 2)
    #expect(String(decoding: data[0..<4], as: UTF8.self) == "RIFF")
    #expect(String(decoding: data[8..<16], as: UTF8.self) == "WAVEfmt ")
    #expect(String(decoding: data[36..<40], as: UTF8.self) == "data")
    func number(_ range: Range<Int>) -> Int {
        data[range].reversed().reduce(0) { $0 << 8 | Int($1) }
    }
    #expect(number(4..<8) == 36 + samples.count * 2)
    #expect(number(22..<24) == 1)
    #expect(number(24..<28) == 44_100)
    #expect(number(34..<36) == 16)
    #expect(number(40..<44) == samples.count * 2)
    // Full scale, and a value beyond it is held at full scale rather than wrapping round.
    #expect(number(50..<52) == Int(Int16.max))
    #expect(number(54..<56) == Int(Int16.max))
}
