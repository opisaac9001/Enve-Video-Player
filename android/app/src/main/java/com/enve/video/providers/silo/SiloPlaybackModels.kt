package com.enve.video.providers.silo

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Playback protocol v3 inside the /api/v2 envelope (docs/playback-api.md,
// docs/architecture/playback-protocol-v3.md). Optional members are null and
// omitted on the wire; the server rejects explicit nulls.

@Serializable
data class SiloPlaybackCapabilities(
    @SerialName("installation_id") val installationId: String? = null,
    val state: String,
    val allowed: Boolean,
    @SerialName("protocol_versions") val protocolVersions: List<Int> = emptyList(),
    val features: List<String> = emptyList(),
    val deliveries: List<String> = emptyList(),
)

@Serializable
data class SiloVideoDecode(
    val codec: String,
    val hardware: Boolean,
    val profiles: List<String>? = null,
    val levels: List<Int>? = null,
    @SerialName("bit_depths") val bitDepths: List<Int>? = null,
    @SerialName("max_width") val maxWidth: Int? = null,
    @SerialName("max_height") val maxHeight: Int? = null,
    @SerialName("max_frame_rate") val maxFrameRate: Double? = null,
    @SerialName("max_bitrate_kbps") val maxBitrateKbps: Int? = null,
    @SerialName("decoder_name") val decoderName: String? = null,
)

@Serializable
data class SiloClientCapabilities(
    @SerialName("video_evidence") val videoEvidence: String,
    @SerialName("audio_evidence") val audioEvidence: String,
    @SerialName("codecs_video") val codecsVideo: List<String>,
    @SerialName("codecs_video_hardware") val codecsVideoHardware: List<String>,
    @SerialName("codecs_audio") val codecsAudio: List<String>,
    val containers: List<String>,
    @SerialName("max_resolution") val maxResolution: String,
    val hdr: Boolean,
    @SerialName("video_decode") val videoDecode: List<SiloVideoDecode>,
)

@Serializable
data class SiloDeliverySubtitles(
    @SerialName("embedded_text") val embeddedText: Boolean,
    @SerialName("sidecar_text") val sidecarText: Boolean,
    @SerialName("ass_styling") val assStyling: Boolean,
    @SerialName("embedded_bitmap") val embeddedBitmap: Boolean,
    @SerialName("sidecar_bitmap") val sidecarBitmap: Boolean,
    @SerialName("font_attachments") val fontAttachments: Boolean,
)

@Serializable
data class SiloDeliveryCapability(
    val enabled: Boolean,
    @SerialName("supported_on_device") val supportedOnDevice: Boolean,
    val containers: List<String>,
    @SerialName("video_codecs") val videoCodecs: List<String>,
    @SerialName("audio_decode_codecs") val audioDecodeCodecs: List<String>,
    @SerialName("audio_passthrough_codecs") val audioPassthroughCodecs: List<String> = emptyList(),
    val subtitles: SiloDeliverySubtitles,
    val features: List<String> = emptyList(),
    @SerialName("auth_header_refresh") val authHeaderRefresh: Boolean,
    @SerialName("validated_claims") val validatedClaims: List<String> = emptyList(),
    val transformations: List<String> = emptyList(),
)

@Serializable
data class SiloDeviceContext(
    val platform: String,
    @SerialName("os_version") val osVersion: String,
    val manufacturer: String,
    val model: String,
    @SerialName("platform_details") val platformDetails: Map<String, String>,
)

@Serializable
data class SiloOutputContext(
    @SerialName("output_context_id") val outputContextId: String,
)

@Serializable
data class SiloPlaybackContext(
    @SerialName("protocol_version") val protocolVersion: Int = 3,
    @SerialName("form_factor") val formFactor: String,
    @SerialName("app_version") val appVersion: String,
    val device: SiloDeviceContext,
    val output: SiloOutputContext,
    val deliveries: Map<String, SiloDeliveryCapability>,
)

@Serializable
data class SiloTrackIdentity(
    val id: String? = null,
    val index: Int? = null,
)

@Serializable
data class SiloSelectedTracks(
    val audio: SiloTrackIdentity? = null,
    val subtitle: SiloTrackIdentity? = null,
)

@Serializable
data class SiloStartBody(
    @SerialName("protocol_version") val protocolVersion: Int = 3,
    @SerialName("installation_id") val installationId: String,
    @SerialName("client_features") val clientFeatures: List<String>,
    @SerialName("file_id") val fileId: String,
    @SerialName("profile_id") val profileId: String,
    @SerialName("playback_attempt_id") val playbackAttemptId: String,
    @SerialName("quality_preference") val qualityPreference: String,
    @SerialName("subtitle_fidelity_preference") val subtitleFidelityPreference: String = "compatible",
    @SerialName("start_position") val startPosition: Double,
    @SerialName("audio_track_index") val audioTrackIndex: Int? = null,
    @SerialName("subtitle_track_index") val subtitleTrackIndex: Int? = null,
    @SerialName("bandwidth_cap_kbps") val bandwidthCapKbps: Int? = null,
    @SerialName("allow_alternate_versions") val allowAlternateVersions: Boolean? = null,
    @SerialName("client_capabilities") val clientCapabilities: SiloClientCapabilities,
    @SerialName("client_playback_context") val clientPlaybackContext: SiloPlaybackContext,
)

@Serializable
data class SiloFailure(val classification: String)

@Serializable
data class SiloReplanBody(
    @SerialName("protocol_version") val protocolVersion: Int = 3,
    @SerialName("installation_id") val installationId: String,
    @SerialName("client_features") val clientFeatures: List<String>,
    val operation: String,
    @SerialName("playback_attempt_id") val playbackAttemptId: String,
    @SerialName("replan_request_id") val replanRequestId: String,
    @SerialName("failed_plan_id") val failedPlanId: String,
    @SerialName("plan_attempt_id") val planAttemptId: String,
    @SerialName("plan_attempt_key") val planAttemptKey: String,
    @SerialName("attempted_plan_keys") val attemptedPlanKeys: List<String>,
    @SerialName("attempt_count") val attemptCount: Int,
    @SerialName("quality_preference") val qualityPreference: String,
    @SerialName("position_seconds") val positionSeconds: Double,
    @SerialName("bandwidth_cap_kbps") val bandwidthCapKbps: Int? = null,
    @SerialName("selected_tracks") val selectedTracks: SiloSelectedTracks,
    val failure: SiloFailure? = null,
    @SerialName("client_capabilities") val clientCapabilities: SiloClientCapabilities,
    @SerialName("client_playback_context") val clientPlaybackContext: SiloPlaybackContext,
)

@Serializable
data class SiloProgressBody(
    @SerialName("installation_id") val installationId: String,
    val sequence: Long,
    val position: Double,
    @SerialName("is_paused") val isPaused: Boolean,
)

@Serializable
data class SiloStopBody(
    @SerialName("installation_id") val installationId: String,
    @SerialName("stop_id") val stopId: String,
    val sequence: Long,
    val position: Double,
    @SerialName("is_paused") val isPaused: Boolean,
)

@Serializable
data class SiloPlaybackMutation(val outcome: String)

@Serializable
data class SiloDecision(
    val outcome: String,
    @SerialName("session_id") val sessionId: String? = null,
    @SerialName("playback_plan") val plan: SiloPlan? = null,
    val terminal: SiloTerminal? = null,
)

@Serializable
data class SiloTerminal(
    val reason: String,
    val message: String = "",
    val retryable: Boolean = false,
)

@Serializable
data class SiloPlan(
    @SerialName("plan_id") val planId: String,
    @SerialName("plan_attempt_key") val planAttemptKey: String,
    @SerialName("session_id") val sessionId: String? = null,
    val delivery: String,
    val stream: SiloStream,
    val timeline: SiloTimeline,
    @SerialName("selected_tracks") val selectedTracks: SiloSelectedTracks = SiloSelectedTracks(),
    val subtitle: SiloSubtitleDecision,
    val source: SiloPlanSource,
    @SerialName("decision_reason") val decisionReason: String = "",
    @SerialName("effective_media_file_id") val effectiveMediaFileId: String,
    @SerialName("active_quality") val activeQuality: String? = null,
)

@Serializable
data class SiloStream(
    val url: String,
    val protocol: String,
    @SerialName("mime_type") val mimeType: String? = null,
    val headers: Map<String, String> = emptyMap(),
)

@Serializable
data class SiloTimeline(
    @SerialName("source_start_seconds") val sourceStartSeconds: Double,
    @SerialName("stream_origin_seconds") val streamOriginSeconds: Double,
    @SerialName("player_start_seconds") val playerStartSeconds: Double,
    @SerialName("timeline_offset_seconds") val timelineOffsetSeconds: Double,
    @SerialName("can_seek_anywhere") val canSeekAnywhere: Boolean,
) {
    fun sourceSeconds(playerSeconds: Double): Double = playerSeconds + timelineOffsetSeconds
    fun playerSeconds(sourceSeconds: Double): Double = (sourceSeconds - timelineOffsetSeconds).coerceAtLeast(0.0)
}

@Serializable
data class SiloPlanSource(
    @SerialName("duration_seconds") val durationSeconds: Double? = null,
)

@Serializable
data class SiloSubtitleDecision(
    val mode: String,
    @SerialName("track_id") val trackId: String? = null,
    val artifact: SiloSubtitleArtifact? = null,
    val inventory: List<SiloSubtitleInventoryItem> = emptyList(),
)

@Serializable
data class SiloSubtitleArtifact(
    val url: String,
    val format: String,
    @SerialName("mime_type") val mimeType: String,
    @SerialName("timing_origin_seconds") val timingOriginSeconds: Double = 0.0,
)

@Serializable
data class SiloSubtitleInventoryItem(
    @SerialName("track_id") val trackId: String,
    @SerialName("combined_index") val combinedIndex: Int,
    val source: String,
    val codec: String? = null,
    val language: String? = null,
    val label: String? = null,
    val forced: Boolean = false,
    val default: Boolean = false,
    val delivery: String,
    val unplayable: Boolean = false,
)
