package com.enve.video.providers.silo

import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.providers.plex.PlexLibrarySort
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SiloPlaybackWireTest {
    private val capabilities = SiloClientCapabilities(
        videoEvidence = "exact", audioEvidence = "declared",
        codecsVideo = listOf("h264"), codecsVideoHardware = listOf("h264"),
        codecsAudio = listOf("aac"), containers = listOf("mp4"), maxResolution = "1080p", hdr = false,
        videoDecode = listOf(SiloVideoDecode(codec = "h264", hardware = true, levels = listOf(41), bitDepths = listOf(8))),
    )
    private val context = SiloPlaybackContext(
        formFactor = "phone", appVersion = "1.0",
        device = SiloDeviceContext("android", "15", "Google", "Pixel 7a", mapOf("sdk_int" to "35")),
        output = SiloOutputContext("0"),
        deliveries = mapOf(
            "original_http" to SiloDeliveryCapability(
                enabled = true, supportedOnDevice = true, containers = listOf("mp4"), videoCodecs = listOf("h264"),
                audioDecodeCodecs = listOf("aac"),
                subtitles = SiloDeliverySubtitles(false, true, false, false, false, false),
                authHeaderRefresh = false,
            ),
        ),
    )

    @Test
    fun startBodyUsesStringIdsAndOmitsAbsentMembers() {
        val body = SiloStartBody(
            installationId = "inst-1", clientFeatures = listOf("playback_plan_v3"), fileId = "42",
            profileId = "profile-1", playbackAttemptId = "enve-attempt-0001", qualityPreference = "auto",
            startPosition = 12.5, clientCapabilities = capabilities, clientPlaybackContext = context,
        )
        val json = siloJson.parseToJsonElement(siloJson.encodeToString(SiloStartBody.serializer(), body)).jsonObject
        assertEquals(JsonPrimitive("42"), json["file_id"])
        assertEquals(3, json["protocol_version"]!!.jsonPrimitive.content.toInt())
        assertEquals("inst-1", json["installation_id"]!!.jsonPrimitive.content)
        assertFalse("audio_track_index" in json)
        assertFalse("subtitle_track_index" in json)
        assertFalse("bandwidth_cap_kbps" in json)
        assertEquals(3, (json["client_playback_context"] as JsonObject)["protocol_version"]!!.jsonPrimitive.content.toInt())
        val decode = (json["client_capabilities"] as JsonObject)["video_decode"].toString()
        assertFalse("null" in decode)
    }

    @Test
    fun replanTrackChangeOmitsSubtitleToTurnItOff() {
        val body = SiloReplanBody(
            installationId = "inst-1", clientFeatures = listOf("playback_plan_v3"), operation = "track_change",
            playbackAttemptId = "enve-attempt-0001", replanRequestId = "enve-replan-0001",
            failedPlanId = "plan:abc", planAttemptId = "enve-plan-attempt-1", planAttemptKey = "v3:abc",
            attemptedPlanKeys = listOf("v3:abc"), attemptCount = 1, qualityPreference = "auto", positionSeconds = 30.0,
            selectedTracks = SiloSelectedTracks(audio = SiloTrackIdentity(index = 1)),
            clientCapabilities = capabilities, clientPlaybackContext = context,
        )
        val json = siloJson.parseToJsonElement(siloJson.encodeToString(SiloReplanBody.serializer(), body)).jsonObject
        val tracks = json["selected_tracks"]!!.jsonObject
        assertFalse("subtitle" in tracks)
        assertEquals("1", tracks["audio"]!!.jsonObject["index"]!!.jsonPrimitive.content)
        assertFalse("failure" in json)
    }

    @Test
    fun decisionDecodesCopyRemuxTimeline() {
        val decision = siloJson.decodeFromString(
            SiloDecision.serializer(),
            """
            {"protocol_version":3,"server_features":[],"outcome":"playable","session_id":"s1",
             "playback_plan":{"protocol_version":3,"plan_id":"plan:1","plan_attempt_key":"v3:1","session_id":"s1",
               "delivery":"server_remux_hls",
               "stream":{"url":"/api/v2/playback/transcode/s1/master.m3u8?st=t","protocol":"hls","headers":{},"header_refresh":"none"},
               "timeline":{"source_start_seconds":600,"stream_origin_seconds":596.2,"player_start_seconds":3.8,
                           "timeline_offset_seconds":596.2,"can_seek_anywhere":false,"seek_restoration":"source_position",
                           "seek_window_start_seconds":596.2},
               "selected_tracks":{"audio":{"id":"file:42:audio:0","index":0}},
               "subtitle":{"mode":"off","inventory":[{"track_id":"file:42:subtitle:0","combined_index":0,"source":"external",
                 "forced":false,"default":false,"hearing_impaired":false,"delivery":"sidecar","url":"/api/v2/stream/s1/subtitles/0.vtt?file_id=42"}]},
               "source":{"media_file_id":"42","duration_seconds":7200,"dv_enhancement_layer":"none","hdr10_plus":false},
               "effective_media_file_id":"42","requested_media_file_id":"42","decision_reason":"container_normalization",
               "claims":{},"effective_recipe":{},"transformations":[],"applied_quirks":[],"runtime_corrections":[],
               "available_qualities":[],"degradation_warnings":[],"subtitle_fidelity_policy":"x"}}
            """.trimIndent(),
        )
        val plan = decision.plan!!
        assertFalse(plan.timeline.canSeekAnywhere)
        assertEquals(600.0, plan.timeline.sourceSeconds(3.8), 1e-9)
        assertEquals(3.8, plan.timeline.playerSeconds(600.0), 1e-9)
        assertEquals(7200.0, plan.source.durationSeconds!!, 0.0)
        assertNull(plan.selectedTracks.subtitle)
        assertEquals(0, plan.subtitle.inventory.single().combinedIndex)
    }

    @Test
    fun terminalDecisionHasNoPlan() {
        val decision = siloJson.decodeFromString(
            SiloDecision.serializer(),
            """{"protocol_version":3,"server_features":[],"outcome":"adaptation_unavailable",
               "terminal":{"reason":"source_unreadable","message":"The file is damaged.","retryable":false}}""",
        )
        assertNull(decision.plan)
        assertEquals("source_unreadable", decision.terminal!!.reason)
    }

    @Test
    fun sortsMapOnlyToAllowlistedFields() {
        assertEquals("rating_tmdb", SiloMediaProvider.catalogSortField(PlexLibrarySort.RATING))
        assertEquals("date_viewed", SiloMediaProvider.catalogSortField(PlexLibrarySort.LAST_VIEWED))
        assertNull(SiloMediaProvider.catalogSortField(PlexLibrarySort.UNPLAYED_COUNT))
    }

    @Test
    fun qualityPreferencesNameServerRungs() {
        assertEquals("auto", SiloMediaProvider.qualityPreference(PlaybackQuality.AUTO))
        assertEquals("original", SiloMediaProvider.qualityPreference(PlaybackQuality.ORIGINAL))
        assertEquals("720p", SiloMediaProvider.qualityPreference(PlaybackQuality.MED_4))
        assertTrue(SiloMediaProvider.maxResolution(PlaybackQuality.LOW_1) == "480p")
    }
}
