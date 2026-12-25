#if canImport(AVFoundation)
import AVFoundation
import ImageIO

/// The server's sheets of small pictures as a film of still frames, which is the only form the system player's scrubber
/// takes them in. Made on the device the first time the player asks.
public actor ScrubPreviewFilm {
    private let previews: ScrubPreviews
    private let sheet: @Sendable (String) async throws -> Data
    private var making: Task<Made, Error>?

    struct Made: Sendable { let start: Data; let frames: [Data] }

    public init(previews: ScrubPreviews, sheet: @escaping @Sendable (String) async throws -> Data) {
        self.previews = previews
        self.sheet = sheet
    }

    public func start() async throws -> Data { try await made().start }
    public func frame(_ n: Int) async throws -> Data {
        let frames = try await made().frames
        guard frames.indices.contains(n) else { throw URLError(.fileDoesNotExist) }
        return frames[n]
    }

    private func made() async throws -> Made {
        if let making { return try await making.value }
        let task = Task { [previews, sheet] in try await Self.make(previews, sheet: sheet) }
        making = task
        return try await task.value
    }

    private static func make(_ previews: ScrubPreviews, sheet: @Sendable (String) async throws -> Data) async throws -> Made {
        guard let width = previews.width, let height = previews.height, let count = previews.count, let interval = previews.intervalSec, count > 0, interval > 0 else {
            throw URLError(.cannotDecodeContentData)
        }
        let every = CMTime(seconds: interval, preferredTimescale: 600)
        let writer = AVAssetWriter(contentType: .mpeg4Movie)
        let collector = Collector()
        writer.outputFileTypeProfile = .mpeg4AppleHLS
        writer.preferredOutputSegmentInterval = every
        writer.initialSegmentStartTime = .zero
        writer.delegate = collector
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: AVVideoProfileLevelH264BaselineAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 1, AVVideoAllowFrameReorderingKey: false, AVVideoAverageBitRateKey: 400_000,
            ] as [String: Any],
        ]
        // Asked first: an input made with settings the device does not take ends the app.
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw URLError(.cannotCreateFile) }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? URLError(.cannotCreateFile) }
        writer.startSession(atSourceTime: .zero)
        var open: (path: String, image: CGImage)?
        for n in 0..<count {
            guard let place = previews.place(of: n) else { break }
            if open?.path != place.sheet {
                guard let source = CGImageSourceCreateWithData(try await sheet(place.sheet) as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw URLError(.cannotDecodeContentData)
                }
                open = (place.sheet, image)
            }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? URLError(.cannotCreateFile) }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard let pool = adaptor.pixelBufferPool, let buffer = draw(open?.image, x: place.x, y: place.y, width: width, height: height, pool: pool),
                  adaptor.append(buffer, withPresentationTime: CMTimeMultiply(every, multiplier: Int32(n))) else { throw writer.error ?? URLError(.cannotCreateFile) }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTimeMultiply(every, multiplier: Int32(count)))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? URLError(.cannotCreateFile) }
        return collector.made
    }

    private static func draw(_ sheet: CGImage?, x: Int, y: Int, width: Int, height: Int, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let made, let picture = sheet?.cropping(to: CGRect(x: x, y: y, width: width, height: height)) else { return nil }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(made), width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        return made
    }

    private final class Collector: NSObject, AVAssetWriterDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var start = Data()
        private var frames: [Data] = []
        var made: Made { lock.withLock { Made(start: start, frames: frames) } }
        func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType) {
            lock.withLock { if segmentType == .initialization { start = data } else { frames.append(data) } }
        }
    }
}
#endif
