import AVFoundation
import CoreMedia
import MiroirCore
import QuartzCore

/// Décode et affiche la vidéo : AVSampleBufferDisplayLayer décode en matériel (VideoToolbox)
/// et chaque image est marquée « afficher immédiatement » → aucune mise en tampon.
public final class VideoRenderer: @unchecked Sendable {
    public let layer = AVSampleBufferDisplayLayer()
    private var assembler: VideoPacketAssembler
    private var format: CMVideoFormatDescription?
    private let lock = NSLock()

    public private(set) var framesDisplayed = 0
    public private(set) var framesDropped = 0
    /// Appelé à chaque image affichée (sur le thread vidéo) — sert au compteur d'i/s.
    public var onFrame: (@Sendable () -> Void)?
    /// Chaque paquet vidéo reçu (taille en octets, heure CACurrentMediaTime) — mesures de réactivité.
    public var onPacket: (@Sendable (Int, Double) -> Void)?

    public init(codec: NALCodec) {
        assembler = VideoPacketAssembler(codec: codec)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        var tb: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &tb)
        if let tb {
            CMTimebaseSetRate(tb, rate: 1)
            layer.controlTimebase = tb
        }
    }

    public func reset(codec: NALCodec) {
        lock.lock(); defer { lock.unlock() }
        assembler = VideoPacketAssembler(codec: codec)
        format = nil
        layer.flushAndRemoveImage()
    }

    public func handle(_ event: StreamEvent) {
        lock.lock(); defer { lock.unlock() }
        switch event {
        case let .config(data):
            assembler.config(data)
        case let .frame(packet):
            onPacket?(packet.data.count, CACurrentMediaTime())
            guard let out = assembler.frame(packet) else { framesDropped += 1; return }
            if let ps = out.newParameterSets {
                format = makeFormat(ps)
                layer.flush()
            }
            guard let format, let sample = makeSample(out.sample, format: format) else { framesDropped += 1; return }
            if layer.status == .failed { layer.flush() }
            layer.enqueue(sample)
            framesDisplayed += 1
            onFrame?()
        default:
            break
        }
    }

    private func makeFormat(_ ps: ParameterSets) -> CMVideoFormatDescription? {
        let sets = ps.ordered
        var desc: CMVideoFormatDescription?
        let pointers = sets.map { set -> UnsafeMutablePointer<UInt8> in
            let p = UnsafeMutablePointer<UInt8>.allocate(capacity: set.count)
            p.initialize(from: set, count: set.count)
            return p
        }
        defer { pointers.forEach { $0.deallocate() } }
        let sizes = sets.map(\.count)
        let ptrs = pointers.map { UnsafePointer($0) }
        let status: OSStatus
        if assembler.codec == .h264 {
            status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault, parameterSetCount: sets.count, parameterSetPointers: ptrs,
                parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &desc)
        } else {
            status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault, parameterSetCount: sets.count, parameterSetPointers: ptrs,
                parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &desc)
        }
        return status == noErr ? desc : nil
    }

    private func makeSample(_ bytes: [UInt8], format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes.count,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                 dataLength: bytes.count, flags: 0, blockBufferOut: &block) == noErr,
              let block else { return nil }
        let copied = bytes.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes.count)
        }
        guard copied == noErr else { return nil }
        var sample: CMSampleBuffer?
        var size = bytes.count
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
                                        sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}
