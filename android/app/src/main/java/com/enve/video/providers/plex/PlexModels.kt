package com.enve.video.providers.plex

import kotlinx.serialization.Serializable

enum class PlexLibraryKind(val plexTypeCode: String) {
    MOVIE("1"),
    SHOW("2"),
    MUSIC("8"),
    PHOTO("13"),
    ;

    val isVideo: Boolean get() = this == MOVIE || this == SHOW
}

data class PlexLibrary(
    val id: String,
    val title: String,
    val kind: PlexLibraryKind,
    val artPath: String?,
    val thumbPath: String?,
    val itemCount: Int?,
    val sourceConnectionId: String? = null,
) {
    val sourceKey: String get() = "$sourceConnectionId:$id"
}

data class PlexGenre(val key: String, val title: String)

enum class PlexSortDirection(val plexSuffix: String) {
    ASCENDING("asc"),
    DESCENDING("desc"),
}

enum class PlexLibrarySort(val plexFieldKey: String, val displayName: String, val defaultDirection: PlexSortDirection) {
    TITLE("titleSort", "Title", PlexSortDirection.ASCENDING),
    YEAR("year", "Year", PlexSortDirection.DESCENDING),
    RELEASE_DATE("originallyAvailableAt", "Release Date", PlexSortDirection.DESCENDING),
    LAST_EPISODE_AIRED("episode.originallyAvailableAt", "Newest Episode", PlexSortDirection.DESCENDING),
    ADDED_AT("addedAt", "Date Added", PlexSortDirection.DESCENDING),
    LAST_VIEWED("lastViewedAt", "Last Viewed", PlexSortDirection.DESCENDING),
    RATING("rating", "Rating", PlexSortDirection.DESCENDING),
    UNPLAYED_COUNT("unviewedLeafCount", "Unplayed Count", PlexSortDirection.DESCENDING),
    DURATION("duration", "Duration", PlexSortDirection.DESCENDING),
    ;

    companion object {
        fun available(kind: PlexLibraryKind): List<PlexLibrarySort> = when (kind) {
            PlexLibraryKind.SHOW -> listOf(TITLE, YEAR, RELEASE_DATE, LAST_EPISODE_AIRED, ADDED_AT, LAST_VIEWED, RATING, UNPLAYED_COUNT)
            else -> listOf(TITLE, YEAR, RELEASE_DATE, ADDED_AT, LAST_VIEWED, RATING, DURATION)
        }
    }
}

// MARK: - Wire DTOs (Plex PMS JSON)

@Serializable
data class PlexMediaContainerEnvelope(val MediaContainer: PlexMediaContainer = PlexMediaContainer())

@Serializable
data class PlexMediaContainer(
    val Metadata: List<PlexMetadataDTO>? = null,
    val Directory: List<PlexDirectoryDTO>? = null,
)

@Serializable
data class PlexDirectoryDTO(
    val key: String? = null,
    val title: String? = null,
    val type: String? = null,
    val art: String? = null,
    val thumb: String? = null,
    val count: Int? = null,
)

@Serializable
data class PlexMetadataDTO(
    val ratingKey: String? = null,
    val key: String? = null,
    val librarySectionID: Int? = null,
    val type: String? = null,
    val title: String? = null,
    val summary: String? = null,
    val year: Int? = null,
    val index: Int? = null,
    val parentIndex: Int? = null,
    val parentRatingKey: String? = null,
    val parentTitle: String? = null,
    val parentThumb: String? = null,
    val grandparentRatingKey: String? = null,
    val grandparentTitle: String? = null,
    val grandparentThumb: String? = null,
    val thumb: String? = null,
    val art: String? = null,
    val duration: Int? = null,
    val viewOffset: Int? = null,
    val viewCount: Int? = null,
    val childCount: Int? = null,
    val leafCount: Int? = null,
    val viewedLeafCount: Int? = null,
    val addedAt: Long? = null,
    val lastViewedAt: Long? = null,
    val studio: String? = null,
    val contentRating: String? = null,
    val rating: Double? = null,
    val audienceRating: Double? = null,
    val originallyAvailableAt: String? = null,
    val Media: List<PlexMediaDTO>? = null,
    val Genre: List<PlexTagDTO>? = null,
    val Director: List<PlexTagDTO>? = null,
    val Writer: List<PlexTagDTO>? = null,
    val Role: List<PlexTagDTO>? = null,
    val Marker: List<PlexMarkerDTO>? = null,
    val Chapter: List<PlexChapterDTO>? = null,
)

@Serializable
data class PlexMarkerDTO(
    val type: String? = null,
    val startTimeOffset: Int? = null,
    val endTimeOffset: Int? = null,
)

@Serializable
data class PlexChapterDTO(
    val index: Int? = null,
    val tag: String? = null,
    val startTimeOffset: Int? = null,
    val endTimeOffset: Int? = null,
)

@Serializable
data class PlexMediaDTO(
    val id: Int? = null,
    val duration: Int? = null,
    val videoCodec: String? = null,
    val audioCodec: String? = null,
    val container: String? = null,
    val videoResolution: String? = null,
    val bitrate: Int? = null,
    val Part: List<PlexPartDTO>? = null,
)

@Serializable
data class PlexPartDTO(
    val id: Int? = null,
    val key: String? = null,
    val duration: Int? = null,
    val container: String? = null,
    val size: Long? = null,
    // "sd" when the server has a generated BIF trickplay index for this part.
    val indexes: String? = null,
    val Stream: List<PlexStreamDTO>? = null,
)

@Serializable
data class PlexStreamDTO(
    val id: Int? = null,
    val streamType: Int? = null,
    val default: Boolean? = null,
    val selected: Boolean? = null,
    val language: String? = null,
    val displayTitle: String? = null,
    val extendedDisplayTitle: String? = null,
    // External (sidecar) subtitle streams carry a key like "/library/streams/<id>";
    // embedded streams don't. `codec`/`format` give the on-disk subtitle format.
    val key: String? = null,
    val codec: String? = null,
    val format: String? = null,
    val forced: Boolean? = null,
)

@Serializable
data class PlexTagDTO(
    val id: Int? = null,
    val tag: String? = null,
    val role: String? = null,
    val thumb: String? = null,
)

@Serializable
data class PlexHubsSearchEnvelope(val MediaContainer: PlexHubsSearchContainer = PlexHubsSearchContainer())

@Serializable
data class PlexHubsSearchContainer(val Hub: List<PlexHubDTO>? = null)

@Serializable
data class PlexHubDTO(
    val type: String? = null,
    val title: String? = null,
    val Metadata: List<PlexMetadataDTO>? = null,
)
