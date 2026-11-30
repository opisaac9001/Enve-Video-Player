package com.enve.video.providers.plex

enum class PlexMarkerKind { INTRO, CREDITS }

data class PlexMarker(val kind: PlexMarkerKind, val startMillis: Int, val endMillis: Int)

data class PlexChapter(val index: Int, val title: String, val startMillis: Int, val endMillis: Int)

data class PlexVideoStream(
    val id: Int,
    val isAudio: Boolean,
    val isDefault: Boolean,
    val isSelected: Boolean,
    val displayTitle: String,
    val language: String? = null,
    val codec: String? = null,
)

data class PlexCastMember(val name: String, val role: String?, val thumbPath: String?)

data class PlexMediaVersion(val id: String, val displayTitle: String)

data class PlexTrickplayInfo(
    val sheetUrlPattern: String,
    val width: Int,
    val height: Int,
    val tileWidth: Int,
    val tileHeight: Int,
    val thumbnailCount: Int,
    val intervalMillis: Int,
)

data class PlexFullMetadata(
    val ratingKey: String,
    val durationMillis: Int,
    val viewOffsetMillis: Int,
    val audioStreams: List<PlexVideoStream>,
    val subtitleStreams: List<PlexVideoStream>,
    val markers: List<PlexMarker>,
    val chapters: List<PlexChapter>,
    val nextEpisode: PlexEpisode?,
    val previousEpisode: PlexEpisode? = null,
    val genres: List<String> = emptyList(),
    val directors: List<String> = emptyList(),
    val writers: List<String> = emptyList(),
    val cast: List<PlexCastMember> = emptyList(),
    val studio: String? = null,
    val contentRating: String? = null,
    val audienceRating: Double? = null,
    val criticRating: Double? = null,
    // Primary media version, for the "1080 · MKV · 3.5 Mbps" QUALITY line.
    val videoResolution: String? = null,
    val container: String? = null,
    val bitrateKbps: Int? = null,
    val mediaVersions: List<PlexMediaVersion> = emptyList(),
    val selectedMediaVersionId: String? = null,
    val trickplay: PlexTrickplayInfo? = null,
    // Part id of the BIF trickplay index, when the server has one ("indexes=sd").
    val bifPartID: Int? = null,
    // Poster path for the lock-screen Now Playing display.
    val artworkPath: String? = null,
) {
    val introMarker: PlexMarker? get() = markers.firstOrNull { it.kind == PlexMarkerKind.INTRO }
    val creditsMarker: PlexMarker? get() = markers.firstOrNull { it.kind == PlexMarkerKind.CREDITS }

    // "1080 · MKV · 3.5 Mbps" — omits the parts the server didn't report.
    val qualityLabel: String?
        get() {
            val parts = buildList {
                videoResolution?.takeIf { it.isNotBlank() }?.let { add(if (it.equals("4k", true)) "4K" else it.removeSuffix("p")) }
                container?.takeIf { it.isNotBlank() }?.let { add(it.uppercase()) }
                bitrateKbps?.takeIf { it > 0 }?.let { add(String.format("%.1f Mbps", it / 1000.0)) }
            }
            return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ")
        }
}

data class PlaybackSource(
    val url: String,
    val startPositionMillis: Long,
)
