import Foundation

// Bodies carry only contract-declared members (v2 rejects unknown properties), encoded with `.convertToSnakeCase`.

struct SiloPlaybackCapabilities: Decodable, Sendable {
    let allowed: Bool
    let state: String
    let installationId: String?
    let protocolVersions: [Int]
    let features: [String]
}

struct SiloClientCapabilities: Encodable, Equatable, Sendable {
    let videoEvidence: String
    let audioEvidence: String
    let codecsVideo: [String]
    let codecsVideoHardware: [String]
    let codecsAudio: [String]
    let containers: [String]
    let maxResolution: String
    let hdr: Bool
    let hdrDetails: SiloHDRCapabilities
    let videoDecode: [SiloVideoDecode]
}

struct SiloHDRCapabilities: Encodable, Equatable, Sendable {
    let hdr10: Bool
    let hdr10Plus: Bool
    let hlg: Bool
    let dolbyVisionProfiles: [Int]
}

struct SiloVideoDecode: Encodable, Equatable, Sendable {
    let codec: String
    let hardware: Bool
    let bitDepths: [Int]
}

struct SiloPlaybackContext: Encodable, Equatable, Sendable {
    let protocolVersion = 3
    let formFactor: String
    let appVersion: String
    let appBuild: String
    let device: SiloDeviceContext
    let output: SiloOutputContext
    let deliveries: [String: SiloDeliveryCapability]

    enum CodingKeys: String, CodingKey {
        case protocolVersion, formFactor, appVersion, appBuild, device, output, deliveries
    }
}

struct SiloDeviceContext: Encodable, Equatable, Sendable {
    let platform: String
    let osVersion: String
    let manufacturer: String
    let model: String
}

struct SiloOutputContext: Encodable, Equatable, Sendable {
    let hdrDetails: SiloHDRCapabilities
}

struct SiloDeliveryCapability: Encodable, Equatable, Sendable {
    let enabled: Bool
    let supportedOnDevice: Bool
    let failureReason: String?
    let containers: [String]
    let videoCodecs: [String]
    let audioDecodeCodecs: [String]
    let audioPassthroughCodecs: [String]
    let subtitles: SiloDeliverySubtitles
    let features: [String]
    let authHeaderRefresh: Bool
    let validatedClaims: [String]
    let transformations: [String]
}

struct SiloDeliverySubtitles: Encodable, Equatable, Sendable {
    let embeddedText: Bool
    let sidecarText: Bool
    let assStyling: Bool
    let embeddedBitmap: Bool
    let sidecarBitmap: Bool
    let fontAttachments: Bool

    static let none = SiloDeliverySubtitles(
        embeddedText: false, sidecarText: false, assStyling: false,
        embeddedBitmap: false, sidecarBitmap: false, fontAttachments: false
    )
}

struct SiloTrackIdentity: Codable, Equatable, Sendable {
    let id: String
    let index: Int?
}

struct SiloSelectedTracks: Codable, Equatable, Sendable {
    let audio: SiloTrackIdentity?
    let subtitle: SiloTrackIdentity?
}

struct SiloPlaybackStartBody: Encodable {
    let protocolVersion = 3
    let installationId: String
    let fileId: String
    let profileId: String
    let playbackAttemptId: String
    let clientFeatures: [String]
    let qualityPreference: String
    let subtitleFidelityPreference = "compatible"
    let startPosition: Double
    let audioTrackIndex: Int?
    let clientCapabilities: SiloClientCapabilities
    let clientPlaybackContext: SiloPlaybackContext

    enum CodingKeys: String, CodingKey {
        case protocolVersion, installationId, fileId, profileId, playbackAttemptId, clientFeatures
        case qualityPreference, subtitleFidelityPreference, startPosition, audioTrackIndex
        case clientCapabilities, clientPlaybackContext
    }
}

struct SiloPlaybackReplanBody: Encodable {
    let protocolVersion = 3
    let installationId: String
    let operation: String
    let playbackAttemptId: String
    let replanRequestId: String
    let failedPlanId: String
    let planAttemptId: String
    let planAttemptKey: String
    let attemptedPlanKeys: [String]
    let attemptCount: Int
    let qualityPreference: String
    let failure: SiloPlaybackFailure?
    let positionSeconds: Double
    let selectedTracks: SiloSelectedTracks
    let clientFeatures: [String]
    let clientCapabilities: SiloClientCapabilities
    let clientPlaybackContext: SiloPlaybackContext

    enum CodingKeys: String, CodingKey {
        case protocolVersion, installationId, operation, playbackAttemptId, replanRequestId
        case failedPlanId, planAttemptId, planAttemptKey, attemptedPlanKeys, attemptCount
        case qualityPreference, failure, positionSeconds, selectedTracks, clientFeatures
        case clientCapabilities, clientPlaybackContext
    }
}

struct SiloPlaybackFailure: Encodable {
    let classification: String
}

struct SiloProgressBody: Encodable {
    let installationId: String
    let sequence: Int64
    let position: Double
    let isPaused: Bool
}

struct SiloStopBody: Encodable {
    let installationId: String
    let stopId: String
    let sequence: Int64
    let position: Double
    let isPaused: Bool
}

struct SiloPlaybackMutation: Decodable {
    let outcome: String
}

struct SiloPlaybackDecision: Decodable {
    let outcome: String
    let sessionId: String?
    let playbackPlan: SiloPlaybackPlan?
    let terminal: SiloPlaybackTerminal?
}

struct SiloPlaybackTerminal: Decodable {
    let reason: String
    let message: String
    let retryable: Bool
}

struct SiloPlaybackPlan: Decodable {
    let planId: String
    let planAttemptKey: String
    let sessionId: String?
    let delivery: String
    let effectiveMediaFileId: String
    let stream: SiloPlanStream
    let timeline: SiloPlanTimeline
    let selectedTracks: SiloSelectedTracks
    let subtitle: SiloSubtitleDecision
    let source: SiloPlanSource
}

struct SiloPlanSource: Decodable {
    let durationSeconds: Double?
}

struct SiloPlanStream: Decodable {
    let url: String
    let `protocol`: String
    let container: String?
    let headers: [String: String]
}

struct SiloPlanTimeline: Decodable {
    let sourceStartSeconds: Double
    let streamOriginSeconds: Double
    let playerStartSeconds: Double
    let timelineOffsetSeconds: Double
    let canSeekAnywhere: Bool
}

struct SiloSubtitleDecision: Decodable {
    let mode: String
    let trackId: String?
    let inventory: [SiloSubtitleInventoryItem]
}

struct SiloSubtitleInventoryItem: Decodable {
    let trackId: String
    let combinedIndex: Int
    let source: String
    let codec: String?
    let language: String?
    let forced: Bool
    let hearingImpaired: Bool
}
