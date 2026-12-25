// 用 macOS 内置 AVAudioUnitTimePitch 做离线变速（保持音高，不变调）。
// 用法： tempo_stretch in.wav out.wav rate     （rate < 1 变慢，如 0.88 = 慢约 13%）
// 输入/输出均为 WAV；输入由 gen_audio_qwen.py 生成（22.05 kHz 单声道 16-bit）。
import AVFoundation

let args = CommandLine.arguments
guard args.count >= 4 else { print("usage: tempo_stretch in.wav out.wav rate"); exit(2) }
let inURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])
let rate = Float(args[3]) ?? 0.88

do {
    let inFile = try AVAudioFile(forReading: inURL)
    let format = inFile.processingFormat
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let pitch = AVAudioUnitTimePitch()
    pitch.rate = rate       // 0.5–2.0；<1 变慢，音高保持不变
    pitch.pitch = 0
    pitch.overlap = 8.0
    engine.attach(player)
    engine.attach(pitch)
    engine.connect(player, to: pitch, format: format)
    engine.connect(pitch, to: engine.mainMixerNode, format: format)
    let maxFrames: AVAudioFrameCount = 4096
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxFrames)
    try engine.start()
    player.scheduleFile(inFile, at: nil, completionHandler: nil)
    player.play()

    let outFile = try AVAudioFile(forWriting: outURL, settings: format.settings)
    let buf = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maxFrames)!
    let target = AVAudioFramePosition(Double(inFile.length) / Double(rate)) + 1024
    var written: AVAudioFramePosition = 0
    while written < target {
        let status = try engine.renderOffline(maxFrames, to: buf)
        if status == .success {
            if buf.frameLength == 0 { break }
            try outFile.write(from: buf)
            written += AVAudioFramePosition(buf.frameLength)
        } else if status == .cannotDoInCurrentContext {
            continue
        } else {
            break
        }
    }
    print("ok rate=\(rate) inFrames=\(inFile.length) outFrames=\(outFile.length)")
} catch {
    print("ERR: \(error)")
    exit(1)
}
