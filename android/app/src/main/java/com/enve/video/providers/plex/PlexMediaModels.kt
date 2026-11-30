package com.enve.video.providers.plex

data class PlexMovie(
    val id: String,
    val ratingKey: String,
    val title: String,
    val year: Int?,
    val summary: String?,
    val contentRating: String?,
    val studio: String?,
    val audienceRating: Double?,
    val criticRating: Double?,
    val durationMillis: Int?,
    val viewOffsetMillis: Int?,
    val viewCount: Int?,
    val thumbPath: String?,
    val artPath: String?,
    val partKey: String?,
    val addedAt: Long?,
    val genres: List<String> = emptyList(),
    val directors: List<String> = emptyList(),
    val writers: List<String> = emptyList(),
    val lastViewedAt: Long? = null,
    val librarySectionID: String? = null,
) {
    val hasResume: Boolean
        get() {
            val off = viewOffsetMillis ?: return false
            val dur = durationMillis ?: return false
            return dur > 0 && off > 60_000 && off < dur * 0.95
        }
    val isWatched: Boolean get() = (viewCount ?: 0) > 0
}

data class PlexShow(
    val id: String,
    val ratingKey: String,
    val title: String,
    val year: Int?,
    val summary: String?,
    val contentRating: String?,
    val audienceRating: Double?,
    val criticRating: Double?,
    val thumbPath: String?,
    val artPath: String?,
    val childCount: Int?,
    val leafCount: Int?,
    val viewedLeafCount: Int?,
    val addedAt: Long?,
    val genres: List<String> = emptyList(),
    val studio: String?,
    val lastViewedAt: Long? = null,
    val librarySectionID: String? = null,
) {
    val unwatchedCount: Int?
        get() {
            val leaf = leafCount ?: return null
            val viewed = viewedLeafCount ?: return null
            return leaf - viewed
        }
    val isWatched: Boolean
        get() {
            val leaf = leafCount ?: return false
            val viewed = viewedLeafCount ?: return false
            return leaf > 0 && viewed >= leaf
        }
}

data class PlexSeason(
    val id: String,
    val ratingKey: String,
    val title: String,
    val index: Int?,
    val leafCount: Int?,
    val viewedLeafCount: Int?,
    val thumbPath: String?,
    val artPath: String?,
    val parentRatingKey: String?,
    val parentTitle: String?,
) {
    val unwatchedCount: Int?
        get() {
            val leaf = leafCount ?: return null
            val viewed = viewedLeafCount ?: return null
            return leaf - viewed
        }
}

data class PlexEpisode(
    val id: String,
    val ratingKey: String,
    val title: String,
    val summary: String?,
    val index: Int?,
    val parentIndex: Int?,
    val durationMillis: Int?,
    val viewOffsetMillis: Int?,
    val viewCount: Int?,
    val thumbPath: String?,
    val artPath: String?,
    val grandparentTitle: String?,
    val grandparentRatingKey: String?,
    val grandparentThumbPath: String?,
    val parentTitle: String?,
    val parentRatingKey: String? = null,
    val partKey: String?,
    val addedAt: Long?,
    val lastViewedAt: Long? = null,
    val librarySectionID: String? = null,
) {
    val hasResume: Boolean
        get() {
            val off = viewOffsetMillis ?: return false
            val dur = durationMillis ?: return false
            return dur > 0 && off > 60_000 && off < dur * 0.95
        }
    val isWatched: Boolean get() = (viewCount ?: 0) > 0
    val seasonEpisodeLabel: String
        get() {
            val s = parentIndex?.let { "S%02d".format(it) } ?: ""
            val e = index?.let { "E%02d".format(it) } ?: ""
            return s + e
        }
}

sealed interface PlexHubItem {
    data class Movie(val movie: PlexMovie) : PlexHubItem
    data class Episode(val episode: PlexEpisode) : PlexHubItem
    data class Show(val show: PlexShow) : PlexHubItem

    val id: String
        get() = when (this) {
            is Movie -> "movie-${movie.id}"
            is Episode -> "ep-${episode.id}"
            is Show -> "show-${show.id}"
        }

    val ratingKey: String
        get() = when (this) {
            is Movie -> movie.ratingKey
            is Episode -> episode.ratingKey
            is Show -> show.ratingKey
        }

    val title: String
        get() = when (this) {
            is Movie -> movie.title
            is Episode -> episode.grandparentTitle ?: episode.title
            is Show -> show.title
        }

    val subtitle: String?
        get() = when (this) {
            is Movie -> movie.year?.toString()
            is Episode -> {
                val label = episode.seasonEpisodeLabel
                if (label.isEmpty()) episode.title else "$label · ${episode.title}"
            }
            is Show -> null
        }

    // Owning library section, when the source reports one (raw section key).
    val librarySectionID: String?
        get() = when (this) {
            is Movie -> movie.librarySectionID
            is Episode -> episode.librarySectionID
            is Show -> show.librarySectionID
        }

    // Portrait key for poster cards.
    val thumbnailKey: String?
        get() = when (this) {
            is Movie -> movie.thumbPath ?: movie.artPath
            is Episode -> episode.grandparentThumbPath ?: episode.thumbPath ?: episode.artPath
            is Show -> show.thumbPath ?: show.artPath
        }

    // Landscape key for wide Continue Watching cards.
    val wideArtKey: String?
        get() = when (this) {
            is Movie -> movie.artPath ?: movie.thumbPath
            is Episode -> episode.thumbPath ?: episode.artPath ?: episode.grandparentThumbPath
            is Show -> show.artPath ?: show.thumbPath
        }

    val progressFraction: Double?
        get() = when (this) {
            is Movie -> fraction(movie.viewOffsetMillis, movie.durationMillis)
            is Episode -> fraction(episode.viewOffsetMillis, episode.durationMillis)
            is Show -> null
        }

    val isWatched: Boolean
        get() = when (this) {
            is Movie -> movie.isWatched
            is Episode -> episode.isWatched
            is Show -> show.isWatched
        }

    val addedAt: Long?
        get() = when (this) {
            is Movie -> movie.addedAt
            is Episode -> episode.addedAt
            is Show -> show.addedAt
        }

    // Epoch seconds the item was last played — drives chronological Continue Watching.
    val lastViewedAt: Long?
        get() = when (this) {
            is Movie -> movie.lastViewedAt
            is Episode -> episode.lastViewedAt
            is Show -> show.lastViewedAt
        }
}

private fun fraction(offset: Int?, duration: Int?): Double? {
    if (offset == null || duration == null || duration <= 0) return null
    return minOf(1.0, offset.toDouble() / duration.toDouble())
}
