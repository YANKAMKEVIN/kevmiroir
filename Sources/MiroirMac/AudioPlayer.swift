import AVFoundation
import MiroirCore

/// Joue le son du téléphone (PCM 16 bits, 48 kHz, stéréo) avec une file très courte :
/// si le retard dépasse `maxQueuedSeconds`, on jette des paquets pour rester synchro avec l'image.
public final class AudioPlayer: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
    /// Compteur partagé avec les rappels d'AVAudio. Il ne faut surtout pas que ces rappels retiennent
    /// `self` : sinon la dernière référence au lecteur peut tomber sur la file d'AVAudio, et la
    /// destruction du moteur y attend cette même file (blocage puis plantage).
    private final class QueueCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var frames = 0
        func add(_ n: Int) { lock.lock(); frames += n; lock.unlock() }
        var seconds: Double { lock.lock(); defer { lock.unlock() }; return Double(frames) / 48_000 }
    }
    private let queued = QueueCounter()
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
        if queued.seconds > maxQueuedSeconds { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        let l = buffer.floatChannelData![0], r = buffer.floatChannelData![1]
        packet.data.withUnsafeBytes { raw in
            let s = raw.bindMemory(to: Int16.self)
            for i in 0..<frames {
                l[i] = Float(Int16(littleEndian: s[2 * i])) / 32768
                r[i] = Float(Int16(littleEndian: s[2 * i + 1])) / 32768
            }
        }
        queued.add(frames)
        let counter = queued
        node.scheduleBuffer(buffer) { counter.add(-frames) }
    }
}
