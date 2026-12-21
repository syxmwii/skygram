import Foundation
import AVFoundation
import SwiftSignalKit
import OpusBinding
import FFMpegBinding
import AudioWaveform

// The voice of a recorded voice message (Ogg Opus, 48 kHz, mono) is decoded, changed by the effect and encoded to Opus
// again, so the message carries the changed voice itself. Everything happens on the device.
//
// The robot and part of the walkie-talkie are simple sample processing (ring modulation, a comb filter, soft clipping);
// the rest are AVAudioEngine's own units rendered offline. The loudness after the effect is brought back to that of the
// recording, so the message is neither quieter nor louder.

public struct ProcessedVoice {
    public let data: Data
    public let duration: Double
    /// The waveform of the changed voice, as the recorder makes it (100 values of 5 bits).
    public let waveform: Data
}

private let sampleRate: Double = 48000.0
// An Opus frame of Telegram's recorder: 20 ms at 48 kHz.
private let opusFrameSamples = 960

/// The longest voice an effect is made for: the whole voice is in memory while it is processed (the recording and the
/// changed voice as floats, a little over 8 bytes a sample: some 250 MB at this length).
public let voiceEffectMaximumDuration: Double = 10.0 * 60.0

/// The recording `data` with `effect`, on a background queue; nil if it could not be processed or is longer than
/// `voiceEffectMaximumDuration`. Disposing stops the work.
public func processVoice(_ effect: VoiceEffect, data: Data) -> Signal<ProcessedVoice?, NoError> {
    return Signal { subscriber in
        let isCancelled = Atomic<Bool>(value: false)
        Queue.concurrentDefaultQueue().async {
            let result = processVoiceSynchronously(effect: effect, data: data, isCancelled: {
                return isCancelled.with { $0 }
            })
            if !isCancelled.with({ $0 }) {
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
        }
        return ActionDisposable {
            let _ = isCancelled.swap(true)
        }
    }
}

private func processVoiceSynchronously(effect: VoiceEffect, data: Data, isCancelled: () -> Bool) -> ProcessedVoice? {
    // The Opus reader reads files. A recording that was recorded more is two streams glued with a second header, which
    // the reader stops at (Telegram's player, on FFmpeg, does not): it is first copied into one stream by FFmpeg, the way
    // the recorder itself trims a recording.
    let name = "voice-effect-\(UInt64.random(in: 0 ... UInt64.max))"
    let sourcePath = NSTemporaryDirectory() + name + "-source.ogg"
    let path = NSTemporaryDirectory() + name + ".ogg"
    guard (try? data.write(to: URL(fileURLWithPath: sourcePath))) != nil else {
        return nil
    }
    defer {
        try? FileManager.default.removeItem(atPath: sourcePath)
        try? FileManager.default.removeItem(atPath: path)
    }
    let decodedPath = FFMpegOpusTrimmer.trim(sourcePath, to: path, start: 0.0, end: voiceEffectMaximumDuration + 60.0) ? path : sourcePath
    guard let input = decodeOpus(path: decodedPath, isCancelled: isCancelled), !input.isEmpty else {
        return nil
    }
    var output: [Float]
    switch effect {
    case .none:
        output = input
    case .chipmunk:
        output = renderTimePitch(input, cents: 750.0, isCancelled: isCancelled)
    case .robot:
        output = robot(input)
    case .echo:
        let delay = AVAudioUnitDelay()
        delay.delayTime = 0.27
        delay.feedback = 38.0
        delay.lowPassCutoff = 5000.0
        delay.wetDryMix = 40.0
        output = render(input, units: [delay], tailSeconds: 0.9, isCancelled: isCancelled) ?? []
    case .giant:
        output = renderTimePitch(input, cents: -550.0, isCancelled: isCancelled)
    case .walkieTalkie:
        output = walkieTalkie(input, isCancelled: isCancelled)
    case .cave:
        let reverb = AVAudioUnitReverb()
        reverb.loadFactoryPreset(.cathedral)
        reverb.wetDryMix = 45.0
        output = render(input, units: [reverb], tailSeconds: 1.2, isCancelled: isCancelled) ?? []
    }
    if output.isEmpty || isCancelled() {
        return nil
    }
    matchLoudness(&output, to: input)
    guard let encoded = encodeOpus(output) else {
        return nil
    }
    return ProcessedVoice(data: encoded, duration: Double(output.count) / sampleRate, waveform: makeWaveform(output))
}

// MARK: - Opus

private func decodeOpus(path: String, isCancelled: () -> Bool) -> [Float]? {
    guard let reader = OggOpusReader(path: path) else {
        return nil
    }
    // The longest Opus packet is 120 ms.
    let chunk = 5760
    var buffer = [Int16](repeating: 0, count: chunk)
    var result: [Float] = []
    // About as long as the file says (Telegram records at some 3.8 KB a second), so the array does not double past it.
    let fileSize = ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.doubleValue ?? 0.0
    let estimatedDuration = min(voiceEffectMaximumDuration + 1.0, fileSize / 3800.0 * 1.15 + 1.0)
    result.reserveCapacity(Int(estimatedDuration * sampleRate))
    while true {
        let count = buffer.withUnsafeMutableBytes { bytes -> Int32 in
            return reader.read(bytes.baseAddress!, bufSize: Int32(chunk))
        }
        if count <= 0 {
            break
        }
        for i in 0 ..< Int(count) {
            result.append(Float(buffer[i]) / 32768.0)
        }
        if Double(result.count) > voiceEffectMaximumDuration * sampleRate || isCancelled() {
            return nil
        }
    }
    return result
}

private func encodeOpus(_ samples: [Float]) -> Data? {
    let dataItem = TGDataItem()
    let writer = TGOggOpusWriter()
    guard writer.begin(with: dataItem) else {
        return nil
    }
    // Whole frames only: the last one is filled up with silence, and the stream ends with an empty frame, as a recording
    // of Telegram's does.
    let frameCount = (samples.count + opusFrameSamples - 1) / opusFrameSamples
    var frame = [Int16](repeating: 0, count: opusFrameSamples)
    for index in 0 ..< frameCount {
        let start = index * opusFrameSamples
        for i in 0 ..< opusFrameSamples {
            let position = start + i
            let value = position < samples.count ? samples[position] : 0.0
            frame[i] = Int16(max(-1.0, min(1.0, value)) * 32767.0)
        }
        let written = frame.withUnsafeMutableBytes { bytes -> Bool in
            return writer.writeFrame(bytes.baseAddress!.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(opusFrameSamples * 2))
        }
        if !written {
            return nil
        }
    }
    guard writer.writeFrame(nil, frameByteCount: 0) else {
        return nil
    }
    return dataItem.data()
}

// MARK: - Effects

// Offline rendering through a chain of AVAudioEngine units; `tailSeconds` are rendered after the end (the tail of an
// echo or a hall). In stereo inside: some of the units do not take mono (connecting them throws an exception Swift
// cannot catch), so the voice goes to both channels and the result is their mean. The voice is handed to the player a
// second at a time, just ahead of the rendering, so it is never copied whole.
private func render(_ input: [Float], units: [AVAudioUnit], tailSeconds: Double, isCancelled: () -> Bool) -> [Float]? {
    guard !input.isEmpty, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
        return nil
    }
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    engine.attach(player)
    var previous: AVAudioNode = player
    for unit in units {
        engine.attach(unit)
        engine.connect(previous, to: unit, format: format)
        previous = unit
    }
    engine.connect(previous, to: engine.mainMixerNode, format: format)

    let maximumFrameCount: AVAudioFrameCount = 4096
    do {
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maximumFrameCount)
        try engine.start()
    } catch {
        return nil
    }
    defer {
        player.stop()
        engine.stop()
    }
    guard let target = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maximumFrameCount) else {
        return nil
    }

    let chunkSize = Int(sampleRate)
    var scheduledCount = 0
    func scheduleNextChunk() -> Bool {
        let count = min(chunkSize, input.count - scheduledCount)
        guard count > 0, let chunk = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let channels = chunk.floatChannelData else {
            return false
        }
        chunk.frameLength = AVAudioFrameCount(count)
        input.withUnsafeBufferPointer { samples in
            let start = samples.baseAddress!.advanced(by: scheduledCount)
            channels[0].update(from: start, count: count)
            channels[1].update(from: start, count: count)
        }
        player.scheduleBuffer(chunk, completionHandler: nil)
        scheduledCount += count
        return true
    }
    let _ = scheduleNextChunk()
    let _ = scheduleNextChunk()
    player.play()

    let total = input.count + Int(tailSeconds * sampleRate)
    var result: [Float] = []
    result.reserveCapacity(total)
    while result.count < total {
        if isCancelled() {
            return nil
        }
        while scheduledCount < input.count && scheduledCount < result.count + 2 * chunkSize {
            if !scheduleNextChunk() {
                break
            }
        }
        let frames = min(AVAudioFrameCount(total - result.count), maximumFrameCount)
        guard let status = try? engine.renderOffline(frames, to: target), status == .success, let channels = target.floatChannelData else {
            break
        }
        let left = channels[0]
        let right = target.format.channelCount > 1 ? channels[1] : channels[0]
        for i in 0 ..< Int(target.frameLength) {
            result.append((left[i] + right[i]) * 0.5)
        }
    }
    return result.isEmpty ? nil : result
}

// Higher or lower, at the same speed and length (the unit adds no delay: measured, the voice stays in place).
private func renderTimePitch(_ input: [Float], cents: Float, isCancelled: () -> Bool) -> [Float] {
    let timePitch = AVAudioUnitTimePitch()
    timePitch.pitch = cents
    guard var output = render(input, units: [timePitch], tailSeconds: 0.0, isCancelled: isCancelled) else {
        return []
    }
    if output.count > input.count {
        output.removeLast(output.count - input.count)
    }
    return output
}

// The robot: ring modulation at 50 Hz (the voice buzzes like metal) and a short comb filter with feedback (it rings, as
// out of a tin can).
private func robot(_ input: [Float]) -> [Float] {
    let carrierFrequency = 50.0
    let combDelay = 288
    let feedback: Float = 0.55
    var output = [Float](repeating: 0.0, count: input.count)
    for i in 0 ..< input.count {
        let carrier = Float(sin(2.0 * Double.pi * carrierFrequency * Double(i) / sampleRate))
        var value = input[i] * 0.3 + input[i] * carrier * 0.9
        if i >= combDelay {
            value += output[i - combDelay] * feedback
        }
        output[i] = value
    }
    return output
}

// The walkie-talkie: a narrow band of 450-2600 Hz, overdriven with soft clipping, and a quiet hiss of the air.
private func walkieTalkie(_ input: [Float], isCancelled: () -> Bool) -> [Float] {
    let equalizer = AVAudioUnitEQ(numberOfBands: 2)
    let lowCut = equalizer.bands[0]
    lowCut.filterType = .highPass
    lowCut.frequency = 450.0
    lowCut.bypass = false
    let highCut = equalizer.bands[1]
    highCut.filterType = .lowPass
    highCut.frequency = 2600.0
    highCut.bypass = false
    guard var output = render(input, units: [equalizer], tailSeconds: 0.0, isCancelled: isCancelled) else {
        return []
    }
    if output.count > input.count {
        output.removeLast(output.count - input.count)
    }

    var generator = SystemRandomNumberGenerator()
    for i in 0 ..< output.count {
        let driven = tanhf(output[i] * 4.0) * 0.7
        let hiss = Float.random(in: -1.0 ... 1.0, using: &generator) * 0.012
        output[i] = driven + hiss
    }
    return output
}

// MARK: - Loudness and waveform

// The same mean loudness as the recording, and no clipping on the peaks (changed in place).
private func matchLoudness(_ output: inout [Float], to input: [Float]) {
    func rms(_ samples: [Float]) -> Float {
        var sum: Float = 0.0
        for sample in samples {
            sum += sample * sample
        }
        return samples.isEmpty ? 0.0 : (sum / Float(samples.count)).squareRoot()
    }
    let inputLevel = rms(input)
    let outputLevel = rms(output)
    var gain: Float = 1.0
    if inputLevel > 0.0001 && outputLevel > 0.0001 {
        gain = inputLevel / outputLevel
    }
    var peak: Float = 0.0
    for sample in output {
        peak = max(peak, abs(sample * gain))
    }
    if peak > 0.97 {
        gain *= 0.97 / peak
    }
    if gain == 1.0 {
        return
    }
    for i in 0 ..< output.count {
        output[i] *= gain
    }
}

// The waveform the recorder would have made of this voice: the peaks of 100 equal parts, scaled by 1.8 of their mean
// (at least 2500 of 32767) to 5 bits.
private func makeWaveform(_ samples: [Float]) -> Data {
    let count = 100
    var peaks = [Int64](repeating: 0, count: count)
    if !samples.isEmpty {
        for (index, sample) in samples.enumerated() {
            let value = Int64(min(32767.0, abs(sample) * 32767.0))
            let bucket = index * count / samples.count
            if peaks[bucket] < value {
                peaks[bucket] = value
            }
        }
    }
    let sum = peaks.reduce(0, +)
    let calculatedPeak = max(Int64(2500), Int64(Double(sum) * 1.8 / Double(count)))
    var scaled = Data(count: count * 2)
    scaled.withUnsafeMutableBytes { bytes in
        let values = bytes.baseAddress!.assumingMemoryBound(to: Int16.self)
        for i in 0 ..< count {
            values[i] = Int16(min(31, min(peaks[i], calculatedPeak) * 31 / calculatedPeak))
        }
    }
    let bitstream = AudioWaveform(samples: scaled, peak: 31).makeBitstream()
    return AudioWaveform(bitstream: bitstream, bitsPerSample: 5).makeBitstream()
}
