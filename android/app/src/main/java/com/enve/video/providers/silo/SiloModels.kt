package com.enve.video.providers.silo

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Native Silo /api/v2 DTOs. Every identifier is an opaque string.

@Serializable
data class SiloProblemBody(
    val type: String = "",
    val title: String = "",
    val status: Int = 0,
    val detail: String = "",
)

@Serializable
data class SiloPageInfo(
    @SerialName("has_more") val hasMore: Boolean = false,
    @SerialName("next_cursor") val nextCursor: String? = null,
)

@Serializable
data class SiloLoginRequest(
    val username: String,
    val password: String,
)

@Serializable
data class SiloRefreshRequest(
    @SerialName("refresh_token") val refreshToken: String,
)

@Serializable
data class SiloTokenPair(
    @SerialName("access_token") val accessToken: String,
    @SerialName("refresh_token") val refreshToken: String,
    @SerialName("expires_in") val expiresIn: Long,
    val user: SiloUser? = null,
)

@Serializable
data class SiloUser(
    val id: String,
    val username: String,
    val email: String = "",
    val role: String,
    @SerialName("download_allowed") val downloadAllowed: Boolean = false,
    @SerialName("password_change_required") val passwordChangeRequired: Boolean = false,
)

@Serializable
data class SiloOAuthCompleteRequest(
    val code: String,
    @SerialName("code_verifier") val codeVerifier: String,
)

@Serializable
data class SiloAuthProviderCollection(
    val items: List<SiloAuthProvider> = emptyList(),
    @SerialName("password_login") val passwordLogin: Boolean = true,
)

@Serializable
data class SiloAuthProvider(
    val id: String,
    @SerialName("display_name") val displayName: String,
    val mode: String,
    @SerialName("native_start_path") val nativeStartPath: String? = null,
)

@Serializable
data class SiloServerIdentity(
    @SerialName("server_id") val serverId: String,
)

@Serializable
data class SiloProfileCollection(
    val items: List<SiloProfile> = emptyList(),
)

@Serializable
data class SiloProfile(
    val id: String,
    val name: String,
    @SerialName("is_primary") val isPrimary: Boolean,
    @SerialName("has_pin") val hasPIN: Boolean,
)

@Serializable
data class SiloPinCheck(val pin: String)

@Serializable
data class SiloProfileVerification(
    val valid: Boolean,
    @SerialName("profile_token") val profileToken: String? = null,
)

@Serializable
data class SiloUserLibraryCollection(
    val items: List<SiloUserLibrary> = emptyList(),
)

@Serializable
data class SiloUserLibrary(
    val id: String,
    val name: String,
    val type: String,
    @SerialName("poster_url") val posterURL: String? = null,
)

@Serializable
data class SiloCatalogPage(
    val items: List<SiloCatalogItem> = emptyList(),
    val page: SiloPageInfo = SiloPageInfo(),
    @SerialName("window_cursor") val windowCursor: String = "",
)

@Serializable
data class SiloCatalogItem(
    @SerialName("content_id") val contentID: String,
    val type: String,
    val title: String,
    @SerialName("series_id") val seriesID: String? = null,
    @SerialName("series_title") val seriesTitle: String? = null,
    @SerialName("season_number") val seasonNumber: Int? = null,
    @SerialName("episode_number") val episodeNumber: Int? = null,
    val year: Int? = null,
    val runtime: Int? = null,
    @SerialName("duration_seconds") val durationSeconds: Double? = null,
    @SerialName("position_seconds") val positionSeconds: Double? = null,
    val genres: List<String> = emptyList(),
    val studios: List<String>? = null,
    @SerialName("content_rating") val contentRating: String? = null,
    val overview: String? = null,
    @SerialName("poster_url") val posterURL: String? = null,
    @SerialName("backdrop_url") val backdropURL: String? = null,
    @SerialName("series_poster_url") val seriesPosterURL: String? = null,
    @SerialName("added_at") val addedAt: String? = null,
    @SerialName("rating_tmdb") val ratingTMDB: Double? = null,
    @SerialName("rating_imdb") val ratingIMDB: Double? = null,
    @SerialName("user_state") val userState: SiloUserState? = null,
    @SerialName("sort_metrics") val sortMetrics: SiloSortMetrics? = null,
)

@Serializable
data class SiloUserState(
    val played: Boolean = false,
    @SerialName("watched_count") val watchedCount: Int? = null,
    @SerialName("unplayed_count") val unplayedCount: Int? = null,
)

@Serializable
data class SiloSortMetrics(
    @SerialName("viewed_at") val viewedAt: String? = null,
    @SerialName("play_count") val playCount: Int? = null,
)

@Serializable
data class SiloCatalogFilters(
    val genres: List<String> = emptyList(),
)

@Serializable
data class SiloHomeSectionCollection(
    val sections: List<SiloHomeSection> = emptyList(),
)

@Serializable
data class SiloHomeSection(
    val id: String,
    @SerialName("section_type") val sectionType: String,
    val items: List<SiloCatalogItem> = emptyList(),
)

@Serializable
data class SiloWatchRollup(
    val played: Boolean = false,
    @SerialName("position_seconds") val positionSeconds: Double? = null,
    @SerialName("watched_count") val watchedCount: Int = 0,
    @SerialName("unplayed_count") val unplayedCount: Int = 0,
    @SerialName("last_file_id") val lastFileID: String? = null,
)

@Serializable
data class SiloItemDetail(
    @SerialName("content_id") val contentID: String,
    val type: String,
    val title: String,
    val year: Int? = null,
    val overview: String? = null,
    val runtime: Int? = null,
    @SerialName("content_rating") val contentRating: String? = null,
    val genres: List<String> = emptyList(),
    @SerialName("rating_imdb") val ratingIMDB: Double? = null,
    @SerialName("rating_tmdb") val ratingTMDB: Double? = null,
    val cast: List<SiloCastCredit> = emptyList(),
    val crew: List<SiloCrewCredit> = emptyList(),
    val studios: List<String> = emptyList(),
    @SerialName("poster_url") val posterURL: String? = null,
    @SerialName("backdrop_url") val backdropURL: String? = null,
    @SerialName("series_poster_url") val seriesPosterURL: String? = null,
    @SerialName("season_count") val seasonCount: Int? = null,
    @SerialName("episode_count") val episodeCount: Int? = null,
    @SerialName("series_id") val seriesID: String? = null,
    @SerialName("series_title") val seriesTitle: String? = null,
    @SerialName("season_number") val seasonNumber: Int? = null,
    @SerialName("episode_number") val episodeNumber: Int? = null,
    @SerialName("added_at") val addedAt: String? = null,
    @SerialName("user_data") val userData: SiloWatchRollup? = null,
    @SerialName("user_state") val userState: SiloUserState? = null,
    val versions: List<SiloDetailVersion> = emptyList(),
)

@Serializable
data class SiloDetailVersion(
    @SerialName("file_id") val fileID: String,
    val container: String = "",
    val resolution: String = "",
)

@Serializable
data class SiloCastCredit(
    val name: String,
    val character: String = "",
    @SerialName("photo_url") val photoURL: String? = null,
)

@Serializable
data class SiloCrewCredit(
    val name: String,
    val job: String = "",
)

@Serializable
data class SiloWatchDetail(
    @SerialName("content_id") val contentID: String,
    val type: String,
    val title: String,
    @SerialName("series_id") val seriesID: String? = null,
    @SerialName("season_number") val seasonNumber: Int? = null,
    @SerialName("poster_url") val posterURL: String? = null,
    @SerialName("user_data") val userData: SiloWatchRollup? = null,
    val versions: List<SiloWatchVersion> = emptyList(),
)

@Serializable
data class SiloWatchVersion(
    @SerialName("file_id") val fileID: String,
    val container: String = "",
    val resolution: String = "",
    @SerialName("codec_video") val codecVideo: String = "",
    val hdr: Boolean = false,
    val bitrate: Int = 0,
    @SerialName("duration_seconds") val durationSeconds: Long = 0,
    @SerialName("edition_raw") val editionRaw: String? = null,
    @SerialName("effective_audio_track_index") val effectiveAudioTrackIndex: Int? = null,
    @SerialName("audio_tracks") val audioTracks: List<SiloAudioTrack> = emptyList(),
    val chapters: List<SiloChapter> = emptyList(),
    @SerialName("marker_segments") val markerSegments: List<SiloMarkerSegment> = emptyList(),
)

// Audio tracks carry no index; array position is the track index.
@Serializable
data class SiloAudioTrack(
    val language: String? = null,
    val codec: String? = null,
    val title: String? = null,
    val default: Boolean = false,
)

@Serializable
data class SiloChapter(
    val index: Int,
    val title: String,
    @SerialName("start_seconds") val startSeconds: Double,
    @SerialName("end_seconds") val endSeconds: Double,
)

@Serializable
data class SiloMarkerSegment(
    val kind: String,
    @SerialName("start_seconds") val startSeconds: Double,
    @SerialName("end_seconds") val endSeconds: Double,
)

@Serializable
data class SiloSeasonCollection(
    val items: List<SiloSeason> = emptyList(),
)

@Serializable
data class SiloSeason(
    @SerialName("content_id") val contentID: String,
    @SerialName("season_number") val seasonNumber: Int,
    val title: String,
    @SerialName("episode_count") val episodeCount: Int,
    @SerialName("poster_url") val posterURL: String? = null,
    @SerialName("user_data") val userData: SiloWatchRollup? = null,
)

@Serializable
data class SiloEpisodeCollection(
    val items: List<SiloEpisode> = emptyList(),
)

@Serializable
data class SiloEpisode(
    @SerialName("content_id") val contentID: String,
    @SerialName("season_number") val seasonNumber: Int,
    @SerialName("episode_number") val episodeNumber: Int,
    val title: String,
    val overview: String? = null,
    val runtime: Int = 0,
    @SerialName("still_url") val stillURL: String? = null,
    @SerialName("user_data") val userData: SiloWatchRollup? = null,
)

@Serializable
data class SiloAdminStats(
    @SerialName("total_items") val totalItems: Long,
    @SerialName("total_files") val totalFiles: Long,
    @SerialName("total_users") val totalUsers: Long,
    @SerialName("total_movies") val totalMovies: Long,
    @SerialName("total_shows") val totalShows: Long,
    @SerialName("active_streams") val activeStreams: Long,
    @SerialName("total_storage_bytes") val totalStorageBytes: Long,
)

@Serializable
data class SiloServerStatus(
    @SerialName("started_at") val startedAt: String,
    @SerialName("restart_required") val restartRequired: Boolean,
    @SerialName("restart_required_reason") val restartRequiredReason: String? = null,
    @SerialName("restart_requested") val restartRequested: Boolean,
)

@Serializable
data class SiloLibraryCollection(
    val items: List<SiloLibrary> = emptyList(),
)

@Serializable
data class SiloLibrary(
    val id: String,
    val name: String,
    val type: String,
    val enabled: Boolean = true,
    @SerialName("last_scanned_at") val lastScannedAt: String? = null,
)

@Serializable
data class SiloLibraryIdBody(
    @SerialName("library_id") val libraryID: String,
)

@Serializable
data class SiloLibraryRefreshBody(val mode: String)

@Serializable
data class SiloAdminSessionCollection(
    val items: List<SiloPlaybackSession> = emptyList(),
    val page: SiloPageInfo = SiloPageInfo(),
)

@Serializable
data class SiloPlaybackSession(
    @SerialName("session_id") val sessionID: String,
    val username: String,
    @SerialName("profile_name") val profileName: String? = null,
    @SerialName("media_title") val mediaTitle: String,
    @SerialName("media_type") val mediaType: String,
    @SerialName("position_seconds") val positionSeconds: Double,
    @SerialName("is_paused") val isPaused: Boolean,
    @SerialName("play_method") val playMethod: String,
    @SerialName("client_name") val clientName: String? = null,
)

// POST /sync/progress: offline-queued writes merged last-write-wins on updated_at.
@Serializable
data class SiloProgressSyncRequest(
    val items: List<SiloProgressSyncItem>,
)

@Serializable
data class SiloProgressSyncItem(
    @SerialName("client_ref") val clientRef: String,
    @SerialName("media_item_id") val mediaItemId: String,
    @SerialName("position_ms") val positionMs: Long,
    @SerialName("duration_ms") val durationMs: Long,
    @SerialName("force_overwrite") val forceOverwrite: Boolean,
    @SerialName("updated_at") val updatedAt: String,
)

@Serializable
data class SiloProgressSyncBatchResult(
    val items: List<SiloProgressSyncResult> = emptyList(),
)

// "success" includes writes the server kept its newer position for.
@Serializable
data class SiloProgressSyncResult(
    val index: Int,
    @SerialName("client_ref") val clientRef: String? = null,
    @SerialName("media_item_id") val mediaItemId: String,
    val status: String,
    val failure: SiloProblemBody? = null,
)
