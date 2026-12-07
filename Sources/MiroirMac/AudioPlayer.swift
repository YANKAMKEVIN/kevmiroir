import AVFoundation
import MiroirCore

/// Joue le son du téléphone (PCM 16 bits, 48 kHz, stéréo) avec une file très courte :
/// si le retard dépasse `maxQueuedSeconds`, on jette des paquets pour rester synchro avec l'image.
public final class AudioPlayer: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
    private let lock = NSLock()
    private var queuedFrames = 0
    public var maxQueuedSeconds = 0.08
    public var volume: Float {
        get { node.volume }
        set { node.volume = newValue }
    }

    public init() {}

    public func start() throws {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        node.play()
    }

    public func stop() {
        node.stop()
        engine.stop()
    }

    public func handle(_ event: StreamEvent) {
        guard case let .frame(packet) = event else { return }
        let frames = packet.data.count / 4
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }
        lock.lock()
        let tooLate = Double(queuedFrames) / 48_000 > maxQueuedSeconds
        lock.unlock()
        if tooLate { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        let l = buffer.floatChannelData![0], r = buffer.floatChannelData![1]
        packet.data.withUnsafeBytes { raw in
            let s = raw.bindMemory(to: Int16.self)
            for i in 0..<frames {
                l[i] = Float(Int16(littleEndian: s[2 * i])) / 32768
                r[i] = Float(Int16(littleEndian: s[2 * i + 1])) / 32768
            }
        }
        lock.lock(); queuedFrames += frames; lock.unlock()
        node.scheduleBuffer(buffer) { [weak self] in
            guard let self else { return }
            self.lock.lock(); self.queuedFrames -= frames; self.lock.unlock()
        }
    }
}
