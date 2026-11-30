package com.enve.video.providers.silo

import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecProfileLevel as PL
import android.media.MediaCodecList
import android.os.Build
import com.enve.video.BuildConfig

// What this device's ExoPlayer can play, as protocol-v3 `exact` video evidence
// enumerated from MediaCodecList. Audio is `declared`: the bundled FFmpeg
// decoder covers the surround codecs, and passthrough is never claimed.
internal object SiloDeviceCapabilities {
    private val audioCodecs = listOf("aac", "mp3", "ac3", "eac3", "dts", "truehd", "flac", "alac", "opus", "vorbis", "pcm_s16le", "pcm_s24le")
    private val hlsAudioCodecs = listOf("aac", "mp3", "ac3", "eac3", "flac", "opus")
    private val originalContainers = listOf("mp4", "m4v", "mov", "mkv", "webm", "mpegts", "ts", "avi", "flv", "ogg")
    private val textOnlySubtitles = SiloDeliverySubtitles(
        embeddedText = false, sidecarText = true, assStyling = false,
        embeddedBitmap = false, sidecarBitmap = false, fontAttachments = false,
    )

    private val decoders: List<SiloVideoDecode> by lazy {
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { !it.isEncoder }
            .flatMap { info -> info.supportedTypes.mapNotNull { type -> decodeEntry(info, type) } }
    }

    fun clientCapabilities(maxResolution: String): SiloClientCapabilities {
        val hardware = decoders.filter { it.hardware }
        val codecs = hardware.map { it.codec }.distinct()
        return SiloClientCapabilities(
            videoEvidence = "exact",
            audioEvidence = "declared",
            codecsVideo = codecs,
            codecsVideoHardware = codecs,
            codecsAudio = audioCodecs,
            containers = originalContainers,
            maxResolution = maxResolution,
            hdr = false,
            videoDecode = hardware,
        )
    }

    // `progressive` is left out: a forward-only remux can't be range-seeked by ExoPlayer.
    fun playbackContext(): SiloPlaybackContext {
        val codecs = decoders.filter { it.hardware }.map { it.codec }.distinct()
        return SiloPlaybackContext(
            formFactor = "phone",
            appVersion = BuildConfig.VERSION_NAME,
            device = SiloDeviceContext(
                platform = "android",
                osVersion = Build.VERSION.RELEASE,
                manufacturer = Build.MANUFACTURER,
                model = Build.MODEL,
                platformDetails = mapOf("sdk_int" to Build.VERSION.SDK_INT.toString(), "abis" to Build.SUPPORTED_ABIS.joinToString(",")),
            ),
            output = SiloOutputContext(outputContextId = "0"),
            deliveries = mapOf(
                "original_http" to SiloDeliveryCapability(
                    enabled = true, supportedOnDevice = true,
                    containers = originalContainers, videoCodecs = codecs, audioDecodeCodecs = audioCodecs,
                    subtitles = textOnlySubtitles, authHeaderRefresh = false,
                ),
                "hls" to SiloDeliveryCapability(
                    enabled = true, supportedOnDevice = true,
                    containers = listOf("mp4", "mpegts"), videoCodecs = codecs.filter { it == "h264" || it == "hevc" },
                    audioDecodeCodecs = hlsAudioCodecs, subtitles = textOnlySubtitles, authHeaderRefresh = false,
                ),
            ),
        )
    }

    private fun decodeEntry(info: MediaCodecInfo, mime: String): SiloVideoDecode? {
        val codec = when (mime.lowercase()) {
            "video/avc" -> "h264"
            "video/hevc" -> "hevc"
            "video/x-vnd.on2.vp9" -> "vp9"
            "video/av01" -> "av1"
            else -> return null
        }
        val caps = runCatching { info.getCapabilitiesForType(mime) }.getOrNull() ?: return null
        val video = caps.videoCapabilities ?: return null
        val width = video.supportedWidths.upper
        val height = runCatching { video.getSupportedHeightsFor(width).upper }.getOrElse { video.supportedHeights.upper }
        val fps = runCatching { video.getSupportedFrameRatesFor(width, height).upper }.getOrNull()
        val levels = caps.profileLevels.toList()
        return SiloVideoDecode(
            codec = codec,
            hardware = isHardware(info),
            profiles = profileNames(codec, levels).takeIf { it.isNotEmpty() },
            levels = maxLevel(codec, levels)?.let(::listOf),
            bitDepths = bitDepths(codec, levels),
            maxWidth = width,
            maxHeight = height,
            maxFrameRate = fps,
            maxBitrateKbps = video.bitrateRange.upper / 1000,
            decoderName = info.name,
        )
    }

    private fun isHardware(info: MediaCodecInfo): Boolean =
        if (Build.VERSION.SDK_INT >= 29) info.isHardwareAccelerated && !info.isSoftwareOnly
        else !info.name.startsWith("OMX.google.") && !info.name.startsWith("c2.android.")

    // FFmpeg profile names; the server compares them case-insensitively.
    fun profileNames(codec: String, levels: List<PL>): List<String> = levels.mapNotNull { level ->
        when (codec) {
            "h264" -> when (level.profile) {
                PL.AVCProfileConstrainedBaseline -> "constrained baseline"
                PL.AVCProfileBaseline -> "baseline"
                PL.AVCProfileMain -> "main"
                PL.AVCProfileExtended -> "extended"
                PL.AVCProfileHigh, PL.AVCProfileConstrainedHigh -> "high"
                PL.AVCProfileHigh10 -> "high 10"
                PL.AVCProfileHigh422 -> "high 4:2:2"
                PL.AVCProfileHigh444 -> "high 4:4:4 predictive"
                else -> null
            }
            "hevc" -> when (level.profile) {
                PL.HEVCProfileMain -> "main"
                PL.HEVCProfileMain10, PL.HEVCProfileMain10HDR10 -> "main 10"
                PL.HEVCProfileMainStill -> "main still picture"
                else -> if (Build.VERSION.SDK_INT >= 29 && level.profile == PL.HEVCProfileMain10HDR10Plus) "main 10" else null
            }
            else -> null
        }
    }.distinct()

    private fun bitDepths(codec: String, levels: List<PL>): List<Int> {
        val tenBit = levels.any { level ->
            when (codec) {
                "h264" -> level.profile == PL.AVCProfileHigh10
                "hevc" -> level.profile in setOf(PL.HEVCProfileMain10, PL.HEVCProfileMain10HDR10) ||
                    (Build.VERSION.SDK_INT >= 29 && level.profile == PL.HEVCProfileMain10HDR10Plus)
                "vp9" -> level.profile in setOf(PL.VP9Profile2, PL.VP9Profile2HDR) ||
                    (Build.VERSION.SDK_INT >= 29 && level.profile == PL.VP9Profile2HDR10Plus)
                "av1" -> Build.VERSION.SDK_INT >= 29 && level.profile in setOf(PL.AV1ProfileMain10, PL.AV1ProfileMain10HDR10, PL.AV1ProfileMain10HDR10Plus)
                else -> false
            }
        }
        return if (tenBit) listOf(8, 10) else listOf(8)
    }

    // Levels match "at least", so the highest supported one covers the rest.
    // H.264 uses the integer form (4.1 → 41), HEVC general_level_idc (5.1 → 153).
    fun maxLevel(codec: String, levels: List<PL>): Int? = levels.mapNotNull { level ->
        when (codec) {
            "h264" -> avcLevels[level.level]
            "hevc" -> hevcLevels[level.level]
            else -> null
        }
    }.maxOrNull()

    private val avcLevels = mapOf(
        PL.AVCLevel1 to 10, PL.AVCLevel1b to 9, PL.AVCLevel11 to 11, PL.AVCLevel12 to 12, PL.AVCLevel13 to 13,
        PL.AVCLevel2 to 20, PL.AVCLevel21 to 21, PL.AVCLevel22 to 22, PL.AVCLevel3 to 30, PL.AVCLevel31 to 31,
        PL.AVCLevel32 to 32, PL.AVCLevel4 to 40, PL.AVCLevel41 to 41, PL.AVCLevel42 to 42, PL.AVCLevel5 to 50,
        PL.AVCLevel51 to 51, PL.AVCLevel52 to 52,
    ) + if (Build.VERSION.SDK_INT >= 29) {
        mapOf(PL.AVCLevel6 to 60, PL.AVCLevel61 to 61, PL.AVCLevel62 to 62)
    } else {
        emptyMap()
    }

    private val hevcLevels = mapOf(
        PL.HEVCMainTierLevel1 to 30, PL.HEVCHighTierLevel1 to 30, PL.HEVCMainTierLevel2 to 60, PL.HEVCHighTierLevel2 to 60,
        PL.HEVCMainTierLevel21 to 63, PL.HEVCHighTierLevel21 to 63, PL.HEVCMainTierLevel3 to 90, PL.HEVCHighTierLevel3 to 90,
        PL.HEVCMainTierLevel31 to 93, PL.HEVCHighTierLevel31 to 93, PL.HEVCMainTierLevel4 to 120, PL.HEVCHighTierLevel4 to 120,
        PL.HEVCMainTierLevel41 to 123, PL.HEVCHighTierLevel41 to 123, PL.HEVCMainTierLevel5 to 150, PL.HEVCHighTierLevel5 to 150,
        PL.HEVCMainTierLevel51 to 153, PL.HEVCHighTierLevel51 to 153, PL.HEVCMainTierLevel52 to 156, PL.HEVCHighTierLevel52 to 156,
        PL.HEVCMainTierLevel6 to 180, PL.HEVCHighTierLevel6 to 180, PL.HEVCMainTierLevel61 to 183, PL.HEVCHighTierLevel61 to 183,
        PL.HEVCMainTierLevel62 to 186, PL.HEVCHighTierLevel62 to 186,
    )
}
