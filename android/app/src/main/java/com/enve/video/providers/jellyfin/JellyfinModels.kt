package com.enve.video.providers.jellyfin

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

@Serializable
data class JFItemsResponse(val Items: List<JFItem>? = null)

@Serializable
data class JFItem(
    val Id: String,
    val Name: String? = null,
    val Type: String? = null,
    val CollectionType: String? = null,
    val Overview: String? = null,
    val ProductionYear: Int? = null,
    val RunTimeTicks: Long? = null,
    val IndexNumber: Int? = null,
    val ParentIndexNumber: Int? = null,
    val SeriesId: String? = null,
    val SeriesName: String? = null,
    val SeasonId: String? = null,
    val SeasonName: String? = null,
    val ParentId: String? = null,
    val ChildCount: Int? = null,
    val RecursiveItemCount: Int? = null,
    val OfficialRating: String? = null,
    val CommunityRating: Double? = null,
    val Genres: List<String>? = null,
    val People: List<JFPerson>? = null,
    val Studios: List<JFNameItem>? = null,
    val UserData: JFUserData? = null,
    val ImageTags: Map<String, String>? = null,
    val BackdropImageTags: List<String>? = null,
    val MediaStreams: List<JFMediaStream>? = null,
    val MediaSources: List<JFMediaSource>? = null,
    val Chapters: List<JFChapter>? = null,
    val Trickplay: JsonElement? = null,
)

@Serializable
data class JFPerson(
    val Name: String? = null,
    val Role: String? = null,
    val Type: String? = null,
    val Id: String? = null,
    val PrimaryImageTag: String? = null,
)

@Serializable
data class JFNameItem(val Name: String? = null)

@Serializable
data class JFUserData(
    val PlaybackPositionTicks: Long? = null,
    val PlayCount: Int? = null,
    val Played: Boolean? = null,
    val LastPlayedDate: String? = null,
    val UnplayedItemCount: Int? = null,
)

@Serializable
data class JFMediaSource(
    val Id: String? = null,
    val Name: String? = null,
    val MediaStreams: List<JFMediaStream>? = null,
    val Container: String? = null,
    val Bitrate: Long? = null,
    val DefaultAudioStreamIndex: Int? = null,
    val DefaultSubtitleStreamIndex: Int? = null,
    val TranscodingUrl: String? = null,
    val DirectStreamUrl: String? = null,
    val RequiredHttpHeaders: Map<String, String>? = null,
    val ETag: String? = null,
)

@Serializable
data class JFMediaStream(
    val Index: Int? = null,
    val Type: String? = null,
    val Codec: String? = null,
    val Language: String? = null,
    val DisplayTitle: String? = null,
    val IsDefault: Boolean? = null,
    val IsForced: Boolean? = null,
    val IsExternal: Boolean? = null,
    val Height: Int? = null,
)

@Serializable
data class JFChapter(
    val Name: String? = null,
    val StartPositionTicks: Long? = null,
    val ImageTag: String? = null,
)

@Serializable
data class JFTrickplayInfo(
    val Width: Int? = null,
    val Height: Int? = null,
    val TileWidth: Int? = null,
    val TileHeight: Int? = null,
    val ThumbnailCount: Int? = null,
    val Interval: Int? = null,
)

@Serializable
data class JFPlaybackInfoResponse(
    val PlaySessionId: String? = null,
    val MediaSources: List<JFMediaSource>? = null,
)

@Serializable
data class JFMediaSegmentsResponse(val Items: List<JFMediaSegment>? = null)

@Serializable
data class JFMediaSegment(
    val Type: String? = null,
    val StartTicks: Long? = null,
    val EndTicks: Long? = null,
)

@Serializable
data class JFSystemInfo(
    val ProductName: String? = null,
    val ServerName: String? = null,
    val Version: String? = null,
    val Id: String? = null,
)

@Serializable
data class JFQuickConnectInitiate(val Code: String, val Secret: String)

@Serializable
data class JFQuickConnectState(val Authenticated: Boolean = false, val Authentication: String? = null)

@Serializable
data class JFAuthResponse(val AccessToken: String, val User: JFUser)

@Serializable
data class JFUser(val Id: String, val Name: String? = null)
