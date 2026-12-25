import Foundation
#if canImport(AVFoundation) && canImport(VideoToolbox)
import AVFoundation
import VideoToolbox
#endif

/// What this device can play. The server compares it with the file and converts what does not fit.
public struct CapabilityProfile: Codable, Sendable, Hashable {
    public struct Video: Codable, Sendable, Hashable {
        public var codec: String
        public var maxWidth: Int?
        public var maxHeight: Int?
        public var maxBitDepth: Int?
        public var hdr: [String]?

        public init(codec: String, maxWidth: Int? = nil, maxHeight: Int? = nil, maxBitDepth: Int? = nil, hdr: [String]? = nil) {
            self.codec = codec
            self.maxWidth = maxWidth
            self.maxHeight = maxHeight
            self.maxBitDepth = maxBitDepth
            self.hdr = hdr
        }
    }
    public struct Audio: Codable, Sendable, Hashable {
        public var codec: String
        public init(codec: String) { self.codec = codec }
    }
    public var containers: [String]
    public var video: [Video]
    public var audio: [Audio]
    public var audioTrackSwitching: Bool

    public init(containers: [String], video: [Video], audio: [Audio], audioTrackSwitching: Bool = true) {
        self.containers = containers
        self.video = video
        self.audio = audio
        self.audioTrackSwitching = audioTrackSwitching
    }

    /// The same device asking for a converted stream whatever the file is: it opens no file itself. Streams it can play
    /// are still copied, not re-encoded.
    public var convertedOnly: CapabilityProfile {
        var profile = self
        profile.containers = []
        return profile
    }

    /// The most widely playable conversion, for a file that failed when its streams were copied.
    public static let safest = CapabilityProfile(containers: [], video: [.init(codec: "h264", maxWidth: 1920, maxHeight: 1080, maxBitDepth: 8)], audio: [.init(codec: "aac")])
}

#if canImport(AVFoundation) && canImport(VideoToolbox)
extension CapabilityProfile {
    /// Asked of the system, not assumed from the model. The system player opens MP4 and QuickTime files and never
    /// Matroska, so an MKV arrives as a converted stream, usually with nothing re-encoded.
    public static let thisDevice: CapabilityProfile = {
        let plays = { (codecs: String) in AVURLAsset.isPlayableExtendedMIMEType("video/mp4; codecs=\"\(codecs)\"") }
        var video = [Video(codec: "h264", maxWidth: 4096, maxHeight: 2304, maxBitDepth: 8)]
        if plays("hvc1.2.4.L150.90") {
            // The system maps HDR to the screen it is shown on, so these play on any screen.
            video.append(Video(codec: "hevc", maxWidth: 4096, maxHeight: 2304, maxBitDepth: 10, hdr: ["hdr10", "hlg"] + (plays("dvh1.05.06") ? ["dv"] : [])))
        }
        if VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) {
            video.append(Video(codec: "av1", maxWidth: 4096, maxHeight: 2304, maxBitDepth: 10, hdr: ["hdr10", "hlg"]))
        }
        let sound = [("aac", "mp4a.40.2"), ("mp3", "mp4a.6B"), ("alac", "alac"), ("ac3", "ac-3"), ("eac3", "ec-3"), ("flac", "fLaC")]
        return CapabilityProfile(containers: ["mp4", "mov"], video: video, audio: sound.filter { $0.0 == "aac" || plays($0.1) }.map { Audio(codec: $0.0) })
    }()
}
#endif
