import AVFoundation
import UIKit
import VideoToolbox

// `declared` tier (no per-codec probe); no subtitle delivery is claimed, so a selected subtitle is burned in.
struct SiloPlaybackDeviceProfile: Equatable, Sendable {
    let hevc: Bool
    let av1: Bool
    let hdr: Bool
    let vlcEnabled: Bool
    let formFactor: String
    let osVersion: String
    let model: String
    let appVersion: String
    let appBuild: String

    @MainActor
    static var current: SiloPlaybackDeviceProfile {
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let info = Bundle.main.infoDictionary
        return SiloPlaybackDeviceProfile(
            hevc: VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC),
            av1: VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1),
            hdr: AVPlayer.eligibleForHDRPlayback,
            vlcEnabled: UserDefaults.standard.object(forKey: "enveplex.vlcEnabled") as? Bool ?? true,
            formFactor: UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "phone",
            osVersion: UIDevice.current.systemVersion,
            model: machine,
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "1.0",
            appBuild: info?["CFBundleVersion"] as? String ?? "1"
        )
    }

    private var hardwareVideoCodecs: [String] {
        ["h264"] + (hevc ? ["hevc"] : []) + (av1 ? ["av1"] : [])
    }

    private var avPlayerAudioCodecs: [String] { ["aac", "mp3", "ac3", "eac3", "alac", "flac"] }

    private var originalVideoCodecs: [String] {
        vlcEnabled ? hardwareVideoCodecs + ["mpeg4", "mpeg2video", "vp9"] : hardwareVideoCodecs
    }

    private var originalAudioCodecs: [String] {
        vlcEnabled ? avPlayerAudioCodecs + ["opus", "vorbis", "dts", "truehd"] : avPlayerAudioCodecs
    }

    private var originalContainers: [String] {
        vlcEnabled ? ["mp4", "m4v", "mov", "mkv", "webm", "avi"] : ["mp4", "m4v", "mov"]
    }

    private var hdrDetails: SiloHDRCapabilities {
        SiloHDRCapabilities(hdr10: hdr, hdr10Plus: false, hlg: hdr, dolbyVisionProfiles: [])
    }

    var clientCapabilities: SiloClientCapabilities {
        SiloClientCapabilities(
            videoEvidence: "declared",
            audioEvidence: "declared",
            codecsVideo: originalVideoCodecs,
            codecsVideoHardware: hardwareVideoCodecs,
            codecsAudio: originalAudioCodecs,
            containers: originalContainers,
            maxResolution: "2160p",
            hdr: hdr,
            hdrDetails: hdrDetails,
            // AVPlayer has no H.264 High 10 decoder; the declared tier only narrows on it.
            videoDecode: [SiloVideoDecode(codec: "h264", hardware: true, bitDepths: [8])]
        )
    }

    var playbackContext: SiloPlaybackContext {
        SiloPlaybackContext(
            formFactor: formFactor,
            appVersion: appVersion,
            appBuild: appBuild,
            device: SiloDeviceContext(platform: "ios", osVersion: osVersion, manufacturer: "Apple", model: model),
            output: SiloOutputContext(hdrDetails: hdrDetails),
            deliveries: [
                "original_http": delivery(
                    containers: originalContainers,
                    videoCodecs: originalVideoCodecs,
                    audioCodecs: originalAudioCodecs
                ),
                "hls": delivery(
                    containers: ["hls"],
                    videoCodecs: hardwareVideoCodecs,
                    audioCodecs: ["aac", "mp3", "ac3", "eac3"]
                ),
                // AVPlayer needs byte ranges; a chunked remux without a length never starts.
                "progressive": SiloDeliveryCapability(
                    enabled: false,
                    supportedOnDevice: false,
                    failureReason: "byte_ranges_required",
                    containers: [],
                    videoCodecs: [],
                    audioDecodeCodecs: [],
                    audioPassthroughCodecs: [],
                    subtitles: .none,
                    features: [],
                    authHeaderRefresh: false,
                    validatedClaims: [],
                    transformations: []
                )
            ]
        )
    }

    private func delivery(containers: [String], videoCodecs: [String], audioCodecs: [String]) -> SiloDeliveryCapability {
        SiloDeliveryCapability(
            enabled: true,
            supportedOnDevice: true,
            failureReason: nil,
            containers: containers,
            videoCodecs: videoCodecs,
            audioDecodeCodecs: audioCodecs,
            audioPassthroughCodecs: [],
            subtitles: .none,
            features: [],
            authHeaderRefresh: false,
            validatedClaims: [],
            transformations: []
        )
    }

    static func qualityPreference(for quality: PlexVideoQuality) -> String {
        switch quality {
        case .auto:    return "auto"
        case .ultra:   return "1080p-high"
        case .high:    return "1080p-medium"
        case .medium:  return "720p-high"
        case .low:     return "480p"
        case .minimum: return "480p-low"
        }
    }
}
