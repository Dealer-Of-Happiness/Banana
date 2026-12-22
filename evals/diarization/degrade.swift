import AVFoundation
import Foundation

// Make a clean synthetic conversation sound like a phone lying on a meeting
// table: Apple's room reverb over the voices, quieter, with low-heavy
// background noise. Usage: degrade IN.wav OUT.wav preset wetDry snrDb gain
let args = CommandLine.arguments
let input = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
let outURL = URL(fileURLWithPath: args[2])
let presetName = args[3]
let wet = Float(args[4])!
let snr = Double(args[5])!
let gain = Float(args[6])!

let format = input.processingFormat
let engine = AVAudioEngine()
let player = AVAudioPlayerNode()
let reverb = AVAudioUnitReverb()
let presets: [String: AVAudioUnitReverbPreset] = [
    "smallRoom": .smallRoom, "mediumRoom": .mediumRoom, "largeRoom": .largeRoom, "mediumHall": .mediumHall,
]
reverb.loadFactoryPreset(presets[presetName]!)
reverb.wetDryMix = wet
engine.attach(player)
engine.attach(reverb)
// The reverb unit only takes stereo; the player converts the mono file.
let stereo = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
engine.connect(player, to: reverb, format: stereo)
engine.connect(reverb, to: engine.mainMixerNode, format: stereo)
try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 4096)
try engine.start()
player.scheduleFile(input, at: nil)
player.play()

var samples: [Float] = []
let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096)!
let total = AVAudioFramePosition(Double(input.length) / format.sampleRate * 44100) + 44100
while engine.manualRenderingSampleTime < total {
    let count = AVAudioFrameCount(min(4096, total - engine.manualRenderingSampleTime))
    let status = try engine.renderOffline(count, to: buffer)
    guard status == .success else { break }
    samples.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}
engine.stop()

// Low-heavy noise (a leaky integrator over white noise), scaled to the
// requested signal-to-noise ratio against the loud parts of the speech.
var generator = SystemRandomNumberGenerator()
var noise = [Float](repeating: 0, count: samples.count)
var state: Float = 0
for index in noise.indices {
    let white = Float.random(in: -1...1, using: &generator)
    state = 0.97 * state + white
    noise[index] = state
}
let loud = samples.filter { abs($0) > 0.01 }
let speechPower = Double(loud.reduce(0) { $0 + $1 * $1 }) / Double(max(loud.count, 1))
let noisePower = Double(noise.reduce(0) { $0 + $1 * $1 }) / Double(noise.count)
let scale = Float((speechPower / pow(10, snr / 10) / noisePower).squareRoot())
for index in samples.indices {
    samples[index] = max(-1, min(1, (samples[index] + noise[index] * scale) * gain))
}

let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 1, interleaved: false)!
let settings: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100.0, AVNumberOfChannelsKey: 1,
    AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
]
try? FileManager.default.removeItem(at: outURL)
let output = try AVAudioFile(forWriting: outURL, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
let outBuffer = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(samples.count))!
outBuffer.frameLength = AVAudioFrameCount(samples.count)
samples.withUnsafeBufferPointer { outBuffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
try output.write(from: outBuffer)
// A file that is never closed has no valid header.
output.close()
print("frames", samples.count)
