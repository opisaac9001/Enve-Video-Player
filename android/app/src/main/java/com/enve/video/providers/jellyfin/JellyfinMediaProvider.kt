package com.enve.video.providers.jellyfin

import android.os.Build
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.providers.MediaCollection
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.PlaybackStatus
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.providers.plex.PlexFullMetadata
import com.enve.video.providers.plex.PlexGenre
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.providers.plex.PlexLibrarySort
import com.enve.video.providers.plex.PlexChapter
import com.enve.video.providers.plex.PlexMarker
import com.enve.video.providers.plex.PlexMarkerKind
import com.enve.video.providers.plex.PlexMediaVersion
import com.enve.video.providers.plex.PlexMovie
import com.enve.video.providers.plex.PlexSeason
import com.enve.video.providers.plex.PlexShow
import com.enve.video.providers.plex.PlexSortDirection
import com.enve.video.providers.plex.PlexTrickplayInfo
import com.enve.video.providers.plex.PlexVideoStream
import java.net.URLEncoder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

open class JellyfinMediaProvider(
    protected val connection: ServerConnection,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
    private val prefs: PreferencesManager,
) : MediaProvider {

    override val connectionId: String = connection.id

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
    private val clientName = "Enve Video Player"
    private val deviceId by lazy { connection.id }

    open fun normalizedBase(): String = connection.url.trimEnd('/')

    private val token: String? get() = vault.token(connection.id)
    private val tokenQueryName: String get() = if (connection.type == ConnectionType.EMBY) "api_key" else "ApiKey"

    private fun authHeader(includeToken: Boolean = true): String = buildString {
        append("MediaBrowser Client=\"$clientName\", Device=\"${Build.MODEL}\", DeviceId=\"$deviceId\", Version=\"1.0\"")
        if (includeToken) token?.let { append(", Token=\"$it\"") }
    }

    private fun userId(): String = connection.userId ?: error("Jellyfin not authenticated")

    private fun request(path: String, query: Map<String, String> = emptyMap(), method: String = "GET", body: String? = null): Request {
        val q = if (query.isEmpty()) "" else "?" + query.entries.joinToString("&") { (k, v) ->
            "$k=${URLEncoder.encode(v, "UTF-8")}"
        }
        val builder = Request.Builder()
            .url(normalizedBase() + path + q)
            .header("Accept", "application/json")
            .header("Authorization", authHeader())
            .header("X-Emby-Authorization", authHeader())
        token?.let { builder.header("X-Emby-Token", it) }
        when (method) {
            "POST" -> builder.post((body ?: "").toRequestBody("application/json".toMediaType()))
            "DELETE" -> builder.delete()
            else -> builder.get()
        }
        return builder.build()
    }

    private suspend inline fun <reified T> send(req: Request): T = withContext(Dispatchers.IO) {
        InsecureHttp.client.newCall(req).execute().use {
            if (!it.isSuccessful) error("Jellyfin HTTP ${it.code}")
            json.decodeFromString(it.body?.string() ?: error("Empty body"))
        }
    }

    private suspend fun fire(req: Request) = withContext(Dispatchers.IO) {
        runCatching { InsecureHttp.client.newCall(req).execute().close() }
    }

    suspend fun authenticate(username: String, password: String) {
        val body = json.encodeToString(JFAuthRequest(username, password))
        val req = Request.Builder()
            .url(normalizedBase() + "/Users/AuthenticateByName")
            .header("Accept", "application/json")
            .header("Authorization", authHeader(includeToken = false))
            .header("X-Emby-Authorization", authHeader(includeToken = false))
            .post(body.toRequestBody("application/json".toMediaType()))
            .build()
        val result: JFAuthResponse = send(req)
        vault.setToken(connection.id, result.AccessToken)
        connectionStore.update(connection.copy(userId = result.User.Id, isConnected = true))
    }

    // Emby API keys need an explicit user profile for playback.
    suspend fun fetchUsers(): List<JFUser> = send(request("/Users"))

    suspend fun startQuickConnect(): Pair<String, String>? = withContext(Dispatchers.IO) {
        runCatching {
            val req = Request.Builder().url(normalizedBase() + "/QuickConnect/Initiate")
                .header("Accept", "application/json").header("Authorization", authHeader(includeToken = false))
                .post("".toRequestBody("application/json".toMediaType())).build()
            val r: JFQuickConnectInitiate = send(req)
            r.Code to r.Secret
        }.getOrNull()
    }

    suspend fun pollQuickConnect(secret: String): Boolean = withContext(Dispatchers.IO) {
        repeat(150) {
            val state = runCatching {
                send<JFQuickConnectState>(request("/QuickConnect/Connect", mapOf("Secret" to secret)))
            }.getOrNull()
            if (state?.Authenticated == true && state.Authentication != null) {
                return@withContext authenticateWithQuickConnect(state.Authentication)
            }
            kotlinx.coroutines.delay(2000)
        }
        false
    }

    private suspend fun authenticateWithQuickConnect(token: String): Boolean {
        val body = """{"Secret":"$token"}"""
        val req = Request.Builder().url(normalizedBase() + "/Users/AuthenticateWithQuickConnect")
            .header("Accept", "application/json").header("Authorization", authHeader(includeToken = false))
            .post(body.toRequestBody("application/json".toMediaType())).build()
        val result = runCatching { send<JFAuthResponse>(req) }.getOrNull() ?: return false
        vault.setToken(connection.id, result.AccessToken)
        connectionStore.update(connection.copy(userId = result.User.Id, isConnected = true))
        return true
    }

    override suspend fun fetchLibraries(): List<PlexLibrary> {
        val resp: JFItemsResponse = send(request("/Users/${userId()}/Views"))
        return (resp.Items ?: emptyList()).map { item ->
            val kind = when (item.CollectionType) {
                "tvshows" -> PlexLibraryKind.SHOW
                "music" -> PlexLibraryKind.MUSIC
                "photos" -> PlexLibraryKind.PHOTO
                else -> PlexLibraryKind.MOVIE
            }
            PlexLibrary(item.Id, item.Name ?: "Library", kind, null, null, null)
        }
    }

    override suspend fun fetchOnDeck(limit: Int): List<PlexHubItem> {
        val resp: JFItemsResponse = send(request("/Users/${userId()}/Items/Resume", mapOf(
            "Limit" to "$limit", "Recursive" to "true", "MediaTypes" to "Video",
            "Fields" to "Overview,Genres,UserData",
        )))
        return (resp.Items ?: emptyList()).mapNotNull { hubItem(it) }
    }

    override suspend fun fetchRecentlyAdded(limit: Int): List<PlexHubItem> {
        val items: List<JFItem> = send(request("/Users/${userId()}/Items/Latest", mapOf(
            "Limit" to "$limit", "Fields" to "Overview,Genres,UserData",
        )))
        return items.mapNotNull { hubItem(it) }
    }

    override suspend fun fetchItems(
        library: PlexLibrary, sort: PlexLibrarySort, direction: PlexSortDirection,
        genreKey: String?, offset: Int, limit: Int,
    ): List<PlexHubItem> {
        val q = buildMap {
            put("ParentId", library.id)
            put("IncludeItemTypes", if (library.kind == PlexLibraryKind.SHOW) "Series" else "Movie")
            put("Recursive", "true")
            put("StartIndex", "$offset")
            put("Limit", "$limit")
            put("SortBy", jfSortKey(sort))
            put("SortOrder", if (direction == PlexSortDirection.ASCENDING) "Ascending" else "Descending")
            put("Fields", "Overview,Genres,UserData,DateCreated")
            if (genreKey != null) put("Genres", genreKey)
        }
        val resp: JFItemsResponse = send(request("/Users/${userId()}/Items", q))
        return (resp.Items ?: emptyList()).mapNotNull { hubItem(it) }
    }

    override suspend fun fetchGenres(library: PlexLibrary): List<PlexGenre> {
        val resp: JFItemsResponse = send(request("/Genres", mapOf("ParentId" to library.id, "SortBy" to "SortName")))
        return (resp.Items ?: emptyList()).mapNotNull { it.Name?.let { n -> PlexGenre(n, n) } }
    }

    override suspend fun fetchCollections(limit: Int): List<MediaCollection> {
        val resp: JFItemsResponse = send(request("/Users/${userId()}/Items", mapOf(
            "IncludeItemTypes" to "BoxSet",
            "Recursive" to "true",
            "StartIndex" to "0",
            "Limit" to "$limit",
            "SortBy" to "SortName",
            "SortOrder" to "Ascending",
            "Fields" to "Overview,UserData,ChildCount",
        )))
        return (resp.Items ?: emptyList()).map { collection(it) }
    }

    override suspend fun fetchCollectionItems(collectionId: String, offset: Int, limit: Int): List<PlexHubItem> {
        val resp: JFItemsResponse = send(request("/Users/${userId()}/Items", mapOf(
            "ParentId" to collectionId,
            "IncludeItemTypes" to "Movie,Series,Episode",
            "Recursive" to "true",
            "StartIndex" to "$offset",
            "Limit" to "$limit",
            "SortBy" to "SortName",
            "SortOrder" to "Ascending",
            "Fields" to "Overview,Genres,UserData,DateCreated,MediaSources",
        )))
        return (resp.Items ?: emptyList()).mapNotNull { hubItem(it) }
    }

    override suspend fun fetchSeasons(showRatingKey: String): List<PlexSeason> {
        val resp: JFItemsResponse = send(request("/Shows/$showRatingKey/Seasons", mapOf("userId" to userId(), "Fields" to "UserData")))
        return (resp.Items ?: emptyList()).map { item ->
            PlexSeason(
                id = item.Id, ratingKey = item.Id, title = item.Name ?: "Season ${item.IndexNumber ?: 0}",
                index = item.IndexNumber, leafCount = item.ChildCount ?: item.RecursiveItemCount,
                viewedLeafCount = null, thumbPath = imageTag(item, "Primary"), artPath = null,
                parentRatingKey = showRatingKey, parentTitle = item.SeriesName,
            )
        }
    }

    override suspend fun fetchEpisodes(seasonRatingKey: String): List<PlexEpisode> {
        val season = runCatching {
            send<JFItem>(request("/Users/${userId()}/Items/$seasonRatingKey", mapOf("Fields" to "UserData")))
        }.getOrNull()
        val seriesId = season?.SeriesId ?: season?.ParentId
        val resp: JFItemsResponse = if (seriesId != null) {
            send(request("/Shows/$seriesId/Episodes", mapOf(
                "userId" to userId(),
                "SeasonId" to seasonRatingKey,
                "Fields" to "Overview,UserData",
            )))
        } else {
            send(request("/Users/${userId()}/Items", mapOf(
                "ParentId" to seasonRatingKey,
                "IncludeItemTypes" to "Episode",
                "Recursive" to "true",
                "Fields" to "Overview,UserData",
            )))
        }
        return (resp.Items ?: emptyList()).map { episode(it) }
    }

    override suspend fun fetchAllEpisodes(showRatingKey: String): List<PlexEpisode> {
        val resp: JFItemsResponse = send(request("/Shows/$showRatingKey/Episodes", mapOf(
            "userId" to userId(),
            "Fields" to "Overview,UserData",
        )))
        return (resp.Items ?: emptyList()).map { episode(it) }
    }

    override suspend fun search(query: String, limit: Int): List<PlexHubItem> {
        val resp: JFItemsResponse = send(request("/Users/${userId()}/Items", mapOf(
            "searchTerm" to query, "IncludeItemTypes" to "Movie,Series,Episode",
            "Recursive" to "true", "Limit" to "$limit", "Fields" to "Overview,Genres,UserData",
        )))
        return (resp.Items ?: emptyList()).mapNotNull { hubItem(it) }
    }

    override suspend fun fetchItem(ratingKey: String): PlexHubItem? {
        val item: JFItem = runCatching {
            send<JFItem>(request("/Users/${userId()}/Items/$ratingKey", mapOf("Fields" to "Overview,Genres,UserData")))
        }.getOrNull() ?: return null
        return hubItem(item)
    }

    override suspend fun diagnosticDetails(): String? {
        val info = runCatching { send<JFSystemInfo>(request("/System/Info/Public")) }.getOrNull() ?: return null
        val product = info.ProductName?.takeIf { it.isNotBlank() }
        val version = info.Version?.takeIf { it.isNotBlank() }
        val serverName = info.ServerName?.takeIf { it.isNotBlank() }
        return listOfNotNull(product, version?.let { "v$it" }, serverName).joinToString(" · ").takeIf { it.isNotBlank() }
    }

    override fun imageURL(path: String, width: Int, height: Int): String? {
        // path carries "itemId|ImageType" (same scheme as iOS).
        val parts = path.split("|", limit = 2)
        val itemId = parts.firstOrNull() ?: return null
        val type = parts.getOrNull(1) ?: "Primary"
        val q = "?fillWidth=$width&fillHeight=$height&quality=90"
        return withApiKey("/Items/$itemId/Images/$type$q")
    }

    override suspend fun fetchFullMetadata(ratingKey: String, includeNextEpisode: Boolean): PlexFullMetadata? {
        val item: JFItem = runCatching {
            send<JFItem>(request("/Users/${userId()}/Items/$ratingKey", mapOf("Fields" to "MediaStreams,MediaSources,Overview,Genres,People,Studios,Chapters,Trickplay")))
        }.getOrNull() ?: return null
        val source = item.MediaSources?.firstOrNull()
        val streams = source?.MediaStreams?.takeIf { it.isNotEmpty() } ?: item.MediaStreams ?: emptyList()
        val defaultAudioId = source?.DefaultAudioStreamIndex
        val defaultSubtitleId = source?.DefaultSubtitleStreamIndex
        val audio = streams.filter { it.Type == "Audio" }.mapNotNull { s ->
            val id = s.Index ?: return@mapNotNull null
            val isSelected = defaultAudioId?.let { it == id } ?: (s.IsDefault ?: false)
            PlexVideoStream(
                id, true, s.IsDefault ?: isSelected, isSelected,
                s.DisplayTitle ?: s.Language ?: "Audio",
                language = s.Language,
                codec = s.Codec,
            )
        }
        mediaInfoCache[ratingKey] = MediaInfo(source, item.MediaSources ?: emptyList(), audio)
        val subs = streams.filter { it.Type == "Subtitle" }.mapNotNull { s ->
            val id = s.Index ?: return@mapNotNull null
            val isSelected = when {
                defaultSubtitleId == -1 -> false
                defaultSubtitleId != null -> defaultSubtitleId == id
                else -> s.IsDefault ?: false
            }
            PlexVideoStream(
                id, false, s.IsDefault ?: isSelected, isSelected,
                s.DisplayTitle ?: s.Language ?: "Subtitle",
                language = s.Language,
                codec = s.Codec,
            )
        }
        var nextEpisode: PlexEpisode? = null
        var previousEpisode: PlexEpisode? = null
        if (includeNextEpisode && item.SeriesId != null) {
            val all = runCatching { fetchAllEpisodes(item.SeriesId) }.getOrDefault(emptyList())
            val idx = all.indexOfFirst { it.ratingKey == ratingKey }
            if (idx > 0) previousEpisode = all[idx - 1]
            if (idx >= 0 && idx + 1 < all.size) nextEpisode = all[idx + 1]
        }
        val duration = ((item.RunTimeTicks ?: 0) / 10_000).toInt()
        val markers = fetchMediaSegmentMarkers(ratingKey)
        val chapters = chapters(item.Chapters, duration)
        val videoHeight = streams.firstOrNull { it.Type == "Video" }?.Height
        val people = item.People ?: emptyList()
        return PlexFullMetadata(
            ratingKey = item.Id,
            durationMillis = duration,
            viewOffsetMillis = ((item.UserData?.PlaybackPositionTicks ?: 0) / 10_000).toInt(),
            audioStreams = audio, subtitleStreams = subs,
            markers = markers, chapters = chapters,
            nextEpisode = nextEpisode,
            previousEpisode = previousEpisode,
            genres = item.Genres ?: emptyList(),
            directors = people.filter { it.Type == "Director" }.mapNotNull { it.Name },
            writers = people.filter { it.Type == "Writer" }.mapNotNull { it.Name },
            cast = people.filter { it.Type == "Actor" }.mapNotNull { p ->
                p.Name?.let { com.enve.video.providers.plex.PlexCastMember(it, p.Role, p.Id?.let { id -> "$id|Primary" }) }
            },
            studio = item.Studios?.firstOrNull()?.Name,
            contentRating = item.OfficialRating,
            audienceRating = item.CommunityRating,
            videoResolution = videoHeight?.let { "${it}p" },
            container = source?.Container,
            bitrateKbps = source?.Bitrate?.let { (it / 1000).toInt() },
            mediaVersions = mediaVersions(item.MediaSources ?: emptyList()),
            selectedMediaVersionId = source?.Id,
            trickplay = trickplay(item.Id, source?.Id, item.Trickplay),
        )
    }

    private data class MediaInfo(
        val source: JFMediaSource?,
        val sources: List<JFMediaSource>,
        val audioStreams: List<PlexVideoStream>,
    )
    private val mediaInfoCache = mutableMapOf<String, MediaInfo>()
    private data class PlaybackSession(
        val playSessionId: String?,
        val playMethod: String,
        val mediaSourceId: String?,
        val mediaSourceLabel: String?,
        val audioStreamIndex: Int?,
        val subtitleStreamIndex: Int?,
    )
    private val playbackSessions = mutableMapOf<String, PlaybackSession>()

    // These codecs require server transcoding even with the FFmpeg extension.
    private val undecodableAudio = setOf("truehd", "mlp", "dts", "dca")

    override suspend fun playbackUrl(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String?,
        subtitleOffsetMillis: Int,
    ): String {
        val key = token ?: ""
        val info = mediaInfoCache[ratingKey]
        val selectedSource = mediaSourceId
            ?.let { id -> info?.sources?.firstOrNull { it.Id.equals(id, ignoreCase = true) } }
            ?: info?.source
        val chosen = info?.audioStreams?.firstOrNull { it.id == audioStreamId }
            ?: info?.audioStreams?.firstOrNull { it.isSelected }
            ?: info?.audioStreams?.firstOrNull()
        val quality = prefs.qualityBlocking()
        val forceVideoTranscode = quality.maxBitrateKbps > 0
        val forceAudioTranscode = chosen?.codec?.lowercase() in undecodableAudio
        val maxStreamingBitrate = quality.maxBitrateKbps.takeIf { it > 0 }?.times(1000)
        val negotiated = getPlaybackInfo(
            ratingKey = ratingKey,
            maxStreamingBitrate = maxStreamingBitrate,
            mediaSourceId = selectedSource?.Id,
            startTimeTicks = if (offsetMillis > 0 && (forceVideoTranscode || forceAudioTranscode)) offsetMillis.toLong() * 10_000 else null,
            audioStreamIndex = chosen?.id,
            subtitleStreamIndex = subtitleStreamId,
            forceVideoTranscode = forceVideoTranscode,
            forceAudioTranscode = forceAudioTranscode,
            subtitleOffsetMillis = subtitleOffsetMillis,
        )
        if (negotiated != null) {
            val source = selectNegotiatedSource(negotiated.MediaSources, selectedSource?.Id)
            val transcodeUrl = source?.TranscodingUrl?.takeIf { it.isNotBlank() }
            val directStreamUrl = source?.DirectStreamUrl?.takeIf { it.isNotBlank() }
            val shouldTranscode = forceVideoTranscode || forceAudioTranscode
            val chosenUrl = when {
                shouldTranscode && transcodeUrl != null -> transcodeUrl to "Transcode"
                !shouldTranscode && directStreamUrl != null -> directStreamUrl to "DirectStream"
                transcodeUrl != null -> transcodeUrl to "Transcode"
                directStreamUrl != null -> directStreamUrl to "DirectStream"
                else -> null
            }
            if (chosenUrl != null) {
                val playSessionId = playSessionId(chosenUrl.first) ?: negotiated.PlaySessionId
                playbackSessions[ratingKey] = PlaybackSession(
                    playSessionId = playSessionId,
                    playMethod = chosenUrl.second,
                    mediaSourceId = source?.Id ?: selectedSource?.Id,
                    mediaSourceLabel = mediaSourceLabel(source ?: selectedSource),
                    audioStreamIndex = chosen?.id,
                    subtitleStreamIndex = subtitleStreamId,
                )
                return withApiKey(chosenUrl.first)
            }
        }

        if (forceVideoTranscode || forceAudioTranscode) {
            val query = buildMap {
                put(tokenQueryName, key)
                put("DeviceId", deviceId)
                selectedSource?.Id?.let { put("MediaSourceId", it) }
                put("VideoCodec", "hevc,h264,av1,vp9")
                put("AudioCodec", "aac")
                put("AllowVideoStreamCopy", if (forceVideoTranscode) "false" else "true")
                put("AllowAudioStreamCopy", if (forceAudioTranscode) "false" else "true")
                put("TranscodingMaxAudioChannels", "6")
                put("SegmentContainer", "ts")
                put("MinSegments", "1")
                put("BreakOnNonKeyFrames", "true")
                put("StartTimeTicks", "${offsetMillis.toLong().coerceAtLeast(0) * 10_000}")
                val reasons = buildList {
                    if (forceVideoTranscode) add("ContainerBitrateExceedsLimit")
                    if (forceAudioTranscode) add("AudioCodecNotSupported")
                }
                if (reasons.isNotEmpty()) put("TranscodeReasons", reasons.joinToString(","))
                if (forceVideoTranscode) {
                    put("MaxStreamingBitrate", "${quality.maxBitrateKbps * 1000}")
                    put("VideoBitrate", "${quality.maxBitrateKbps * 1000}")
                    put("MaxWidth", quality.videoResolution.substringBefore('x'))
                    put("MaxHeight", quality.videoResolution.substringAfter('x'))
                }
                chosen?.let { put("AudioStreamIndex", "${it.id}") }
                subtitleStreamId?.let {
                    put("SubtitleStreamIndex", "$it")
                    put("SubtitleMethod", "Encode")
                }
                if (subtitleOffsetMillis != 0) put("SubtitleOffset", "$subtitleOffsetMillis")
            }.entries.joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
            playbackSessions[ratingKey] = PlaybackSession(null, "Transcode", selectedSource?.Id, mediaSourceLabel(selectedSource), chosen?.id, subtitleStreamId)
            return "${normalizedBase()}/Videos/$ratingKey/main.m3u8?$query"
        }
        val query = buildMap {
            put("Static", "true")
            put(tokenQueryName, key)
            put("DeviceId", deviceId)
            selectedSource?.Container?.let { put("Container", it) }
            selectedSource?.Id?.let { put("MediaSourceId", it) }
            if (subtitleOffsetMillis != 0) put("SubtitleOffset", "$subtitleOffsetMillis")
        }.entries.joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
        playbackSessions[ratingKey] = PlaybackSession(null, "DirectPlay", selectedSource?.Id, mediaSourceLabel(selectedSource), chosen?.id, subtitleStreamId)
        return "${normalizedBase()}/Videos/$ratingKey/stream?$query"
    }

    override fun playbackStatus(ratingKey: String): PlaybackStatus? {
        val session = playbackSessions[ratingKey] ?: return null
        val method = when (session.playMethod) {
            "DirectPlay" -> "Direct Play"
            "DirectStream" -> "Direct Stream"
            else -> session.playMethod
        }
        return PlaybackStatus(method, session.mediaSourceLabel)
    }

    private suspend fun getPlaybackInfo(
        ratingKey: String,
        maxStreamingBitrate: Int?,
        mediaSourceId: String?,
        startTimeTicks: Long?,
        audioStreamIndex: Int?,
        subtitleStreamIndex: Int?,
        forceVideoTranscode: Boolean,
        forceAudioTranscode: Boolean,
        subtitleOffsetMillis: Int,
    ): JFPlaybackInfoResponse? {
        val body = buildJsonObject {
            put("UserId", userId())
            maxStreamingBitrate?.let { put("MaxStreamingBitrate", it) }
            mediaSourceId?.let { put("MediaSourceId", it) }
            startTimeTicks?.let { put("StartTimeTicks", it) }
            audioStreamIndex?.let { put("AudioStreamIndex", it) }
            subtitleStreamIndex?.let { put("SubtitleStreamIndex", it) }
            if (subtitleOffsetMillis != 0) put("SubtitleOffset", subtitleOffsetMillis)
            put("EnableDirectPlay", !forceVideoTranscode)
            put("EnableDirectStream", !forceVideoTranscode)
            put("EnableTranscoding", true)
            put("AllowVideoStreamCopy", !forceVideoTranscode)
            put("AllowAudioStreamCopy", !forceAudioTranscode)
            put("DeviceProfile", deviceProfile(maxStreamingBitrate))
        }
        val query = buildMap {
            put("UserId", userId())
            maxStreamingBitrate?.let { put("MaxStreamingBitrate", "$it") }
            mediaSourceId?.let { put("MediaSourceId", it) }
            startTimeTicks?.let { put("StartTimeTicks", "$it") }
            audioStreamIndex?.let { put("AudioStreamIndex", "$it") }
            subtitleStreamIndex?.let { put("SubtitleStreamIndex", "$it") }
            if (subtitleOffsetMillis != 0) put("SubtitleOffset", "$subtitleOffsetMillis")
            put("EnableDirectPlay", "${!forceVideoTranscode}")
            put("EnableDirectStream", "${!forceVideoTranscode}")
            put("EnableTranscoding", "true")
            put("AllowVideoStreamCopy", "${!forceVideoTranscode}")
            put("AllowAudioStreamCopy", "${!forceAudioTranscode}")
        }
        return runCatching {
            send<JFPlaybackInfoResponse>(request("/Items/$ratingKey/PlaybackInfo", query, method = "POST", body = json.encodeToString(body)))
        }.getOrNull()
    }

    private fun deviceProfile(maxStreamingBitrate: Int?) = buildJsonObject {
        put("Name", clientName)
        maxStreamingBitrate?.let { put("MaxStreamingBitrate", it) }
        put("CodecProfiles", JsonArray(emptyList()))
        put("TranscodingProfiles", JsonArray(listOf(buildJsonObject {
            put("Type", "Video")
            put("Container", "ts")
            put("Protocol", "hls")
            put("VideoCodec", "hevc,h264")
            put("AudioCodec", "aac,ac3,eac3")
        })))
        put("DirectPlayProfiles", JsonArray(listOf(buildJsonObject {
            put("Type", "Video")
            put("Container", "mp4,mkv,m4v,webm,mov,ts")
            put("VideoCodec", "hevc,h264,h265,vp8,vp9,av1,mpeg4,mpeg2video")
            put("AudioCodec", "aac,mp3,ac3,eac3,flac,opus,vorbis")
        })))
        put("SubtitleProfiles", JsonArray(listOf(
            buildJsonObject { put("Format", "srt"); put("Method", "External") },
            buildJsonObject { put("Format", "ass"); put("Method", "External") },
            buildJsonObject { put("Format", "ssa"); put("Method", "External") },
            buildJsonObject { put("Format", "vtt"); put("Method", "External") },
            buildJsonObject { put("Format", "pgssub"); put("Method", "Encode") },
            buildJsonObject { put("Format", "dvdsub"); put("Method", "Encode") },
        )))
    }

    private fun selectNegotiatedSource(sources: List<JFMediaSource>?, requestedId: String?): JFMediaSource? {
        if (sources.isNullOrEmpty()) return null
        if (!requestedId.isNullOrBlank()) {
            sources.firstOrNull { it.Id.equals(requestedId, ignoreCase = true) }?.let { return it }
        }
        return sources.first()
    }

    private fun withApiKey(urlOrPath: String): String {
        val absolute = if (urlOrPath.startsWith("http", ignoreCase = true)) {
            urlOrPath
        } else {
            normalizedBase().trimEnd('/') + if (urlOrPath.startsWith('/')) urlOrPath else "/$urlOrPath"
        }
        val parsed = absolute.toHttpUrlOrNull() ?: return absolute
        val origin = normalizedBase().toHttpUrlOrNull() ?: return absolute
        if (parsed.scheme != origin.scheme || parsed.host != origin.host || parsed.port != origin.port) return absolute
        val builder = parsed.newBuilder()
        token?.let {
            builder.removeAllQueryParameters("api_key")
            builder.removeAllQueryParameters("ApiKey")
            builder.addQueryParameter(tokenQueryName, it)
        }
        return builder.build().toString()
    }

    private fun playSessionId(urlOrPath: String): String? =
        (if (urlOrPath.startsWith("http", ignoreCase = true)) urlOrPath else "http://placeholder$urlOrPath")
            .toHttpUrlOrNull()
            ?.queryParameter("PlaySessionId")

    override fun downloadInfo(ratingKey: String, partKey: String?): Pair<String, String>? {
        if (token == null) return null
        return withApiKey("/Items/$ratingKey/Download") to "mkv"
    }

    override suspend fun subtitleSidecars(ratingKey: String): List<com.enve.video.core.providers.SidecarSubtitle> {
        if (token == null) return emptyList()
        val item: JFItem = runCatching {
            send<JFItem>(request("/Users/${userId()}/Items/$ratingKey", mapOf("Fields" to "MediaStreams,MediaSources")))
        }.getOrNull() ?: return emptyList()
        val source = item.MediaSources?.firstOrNull() ?: return emptyList()
        val sourceId = source.Id ?: return emptyList()
        // Image subtitles cannot be converted to SRT.
        val textCodecs = setOf("subrip", "srt", "ass", "ssa", "webvtt", "vtt", "mov_text")
        return (source.MediaStreams ?: emptyList()).mapNotNull { s ->
            val index = s.Index ?: return@mapNotNull null
            if (s.Type != "Subtitle" || s.IsExternal != true) return@mapNotNull null
            if ((s.Codec ?: "").lowercase() !in textCodecs) return@mapNotNull null
            com.enve.video.core.providers.SidecarSubtitle(
                url = withApiKey("/Videos/$ratingKey/$sourceId/Subtitles/$index/Stream.srt"),
                ext = "srt",
                language = s.Language,
                displayTitle = s.DisplayTitle ?: s.Language ?: "Subtitle",
                isForced = s.IsForced ?: false,
            )
        }
    }

    override suspend fun reportPlaybackStart(ratingKey: String, offsetMillis: Int) =
        postPlaying("/Sessions/Playing", ratingKey, offsetMillis, paused = false, stopped = false)

    override suspend fun reportPlaybackProgress(ratingKey: String, offsetMillis: Int, durationMillis: Int, paused: Boolean) =
        postPlaying("/Sessions/Playing/Progress", ratingKey, offsetMillis, paused = paused, stopped = false)

    override suspend fun reportPlaybackStop(ratingKey: String, offsetMillis: Int, durationMillis: Int) =
        postPlaying("/Sessions/Playing/Stopped", ratingKey, offsetMillis, paused = false, stopped = true)

    private suspend fun postPlaying(path: String, ratingKey: String, positionMs: Int, paused: Boolean, stopped: Boolean) {
        val session = playbackSessions[ratingKey]
        val body = buildJsonObject {
            put("ItemId", ratingKey)
            session?.mediaSourceId?.let { put("MediaSourceId", it) }
            session?.audioStreamIndex?.let { put("AudioStreamIndex", it) }
            session?.subtitleStreamIndex?.let { put("SubtitleStreamIndex", it) }
            put("PositionTicks", positionMs.toLong() * 10_000)
            if (stopped) put("Failed", false)
            else {
                put("CanSeek", true)
                put("IsPaused", paused)
                put("IsMuted", false)
                put("PlayMethod", session?.playMethod ?: "DirectPlay")
                put("RepeatMode", "RepeatNone")
                put("PlaybackOrder", "Default")
            }
            session?.playSessionId?.let { put("PlaySessionId", it) }
        }
        fire(request(path, method = "POST", body = json.encodeToString(body)))
    }

    override suspend fun setWatched(ratingKey: String) {
        fire(request("/Users/${userId()}/PlayedItems/$ratingKey", method = "POST"))
    }

    override suspend fun setUnwatched(ratingKey: String) {
        fire(request("/Users/${userId()}/PlayedItems/$ratingKey", method = "DELETE"))
    }

    override val supportsServerScan: Boolean = true

    override suspend fun refreshLibrary(libraryId: String) {
        fire(request("/Items/$libraryId/Refresh", mapOf(
            "Recursive" to "true", "MetadataRefreshMode" to "Default", "ImageRefreshMode" to "Default",
        ), method = "POST"))
    }

    override suspend fun refreshAllLibraries() {
        fire(request("/Library/Refresh", method = "POST"))
    }

    private suspend fun fetchMediaSegmentMarkers(ratingKey: String): List<PlexMarker> {
        val response = runCatching {
            send<JFMediaSegmentsResponse>(request("/MediaSegments/$ratingKey"))
        }.getOrNull()
        return (response?.Items ?: emptyList()).mapNotNull { segment ->
            val start = segment.StartTicks?.let { (it / 10_000).toInt() } ?: return@mapNotNull null
            val end = segment.EndTicks?.let { (it / 10_000).toInt() } ?: return@mapNotNull null
            val kind = when (segment.Type?.lowercase()) {
                "intro" -> PlexMarkerKind.INTRO
                "outro", "credits" -> PlexMarkerKind.CREDITS
                else -> return@mapNotNull null
            }
            PlexMarker(kind, start, end)
        }
    }

    private fun chapters(chapters: List<JFChapter>?, durationMillis: Int): List<PlexChapter> {
        data class ChapterStart(val index: Int, val title: String, val startMillis: Int)
        val starts = (chapters ?: emptyList()).mapIndexedNotNull { index, chapter ->
            val start = chapter.StartPositionTicks?.let { (it / 10_000).toInt() } ?: return@mapIndexedNotNull null
            ChapterStart(index, chapter.Name?.ifBlank { null } ?: "Chapter ${index + 1}", start)
        }
        if (starts.isEmpty()) return emptyList()
        return starts.mapIndexed { idx, entry ->
            val end = starts.getOrNull(idx + 1)?.startMillis ?: durationMillis
            PlexChapter(entry.index, entry.title, entry.startMillis, end.coerceAtLeast(entry.startMillis))
        }
    }

    private fun mediaVersions(sources: List<JFMediaSource>): List<PlexMediaVersion> =
        sources.mapIndexedNotNull { index, source ->
            val id = source.Id ?: return@mapIndexedNotNull null
            PlexMediaVersion(id, mediaSourceLabel(source) ?: "Version ${index + 1}")
        }

    private fun mediaSourceLabel(source: JFMediaSource?): String? {
        source ?: return null
        val parts = buildList {
            source.Name?.takeIf { it.isNotBlank() && it != source.Id }?.let { add(it) }
            source.MediaStreams?.firstOrNull { it.Type == "Video" }?.Height?.takeIf { it > 0 }?.let { add("${it}p") }
            source.Container?.takeIf { it.isNotBlank() }?.let { add(it.uppercase()) }
            source.Bitrate?.takeIf { it > 0 }?.let { add(String.format("%.1f Mbps", (it / 1000) / 1000.0)) }
        }
        return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ")
    }

    private fun trickplay(itemId: String, mediaSourceId: String?, raw: JsonElement?): PlexTrickplayInfo? {
        val root = raw as? JsonObject ?: return null
        val resolutionMap = when {
            root.values.any { looksLikeTrickplayInfo(it) } -> root
            mediaSourceId != null && root[mediaSourceId] is JsonObject -> root[mediaSourceId]!!.jsonObject
            else -> root.values.firstOrNull { it is JsonObject } as? JsonObject ?: return null
        }
        val entries = resolutionMap.mapNotNull { (key, value) ->
            val obj = value as? JsonObject ?: return@mapNotNull null
            val width = key.toIntOrNull() ?: obj.int("Width") ?: return@mapNotNull null
            val height = obj.int("Height") ?: return@mapNotNull null
            val tileWidth = obj.int("TileWidth") ?: return@mapNotNull null
            val tileHeight = obj.int("TileHeight") ?: return@mapNotNull null
            val thumbnailCount = obj.int("ThumbnailCount") ?: return@mapNotNull null
            val interval = obj.int("Interval") ?: return@mapNotNull null
            if (width <= 0 || height <= 0 || tileWidth <= 0 || tileHeight <= 0 || thumbnailCount <= 0 || interval <= 0) {
                return@mapNotNull null
            }
            PlexTrickplayInfo(
                sheetUrlPattern = trickplaySheetPattern(itemId, width, mediaSourceId),
                width = width,
                height = height,
                tileWidth = tileWidth,
                tileHeight = tileHeight,
                thumbnailCount = thumbnailCount,
                intervalMillis = interval,
            )
        }
        return entries.minByOrNull { if (it.width >= 160) it.width else Int.MAX_VALUE - it.width }
            ?: entries.maxByOrNull { it.width }
    }

    private fun looksLikeTrickplayInfo(value: JsonElement): Boolean =
        value is JsonObject && value.containsKey("Width") && value.containsKey("Height")

    private fun JsonObject.int(key: String): Int? =
        this[key]?.jsonPrimitive?.intOrNull

    private fun trickplaySheetPattern(itemId: String, width: Int, mediaSourceId: String?): String {
        val base = normalizedBase().trimEnd('/')
        val encodedItem = URLEncoder.encode(itemId, "UTF-8").replace("+", "%20")
        val query = buildMap {
            token?.let { put(tokenQueryName, it) }
            put("DeviceId", deviceId)
            mediaSourceId?.let { put("MediaSourceId", it) }
        }.entries.joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
        return "$base/Videos/$encodedItem/Trickplay/$width/%d.jpg?$query"
    }

    private fun imageTag(item: JFItem, type: String): String? {
        if (type == "Primary" && item.ImageTags?.containsKey("Primary") == true) return "${item.Id}|Primary"
        if (type == "Backdrop" && !item.BackdropImageTags.isNullOrEmpty()) return "${item.Id}|Backdrop"
        return if (item.ImageTags?.containsKey(type) == true) "${item.Id}|$type" else null
    }

    private fun jfSortKey(sort: PlexLibrarySort): String = when (sort) {
        PlexLibrarySort.TITLE -> "SortName"
        PlexLibrarySort.YEAR -> "ProductionYear"
        PlexLibrarySort.RELEASE_DATE -> "PremiereDate"
        PlexLibrarySort.ADDED_AT -> "DateCreated"
        PlexLibrarySort.LAST_VIEWED -> "DatePlayed"
        PlexLibrarySort.RATING -> "CommunityRating"
        PlexLibrarySort.DURATION -> "Runtime"
        else -> "SortName"
    }

    fun hubItem(item: JFItem): PlexHubItem? = when (item.Type) {
        "Movie" -> PlexHubItem.Movie(movie(item))
        "Series" -> PlexHubItem.Show(show(item))
        "Episode" -> PlexHubItem.Episode(episode(item))
        else -> null
    }

    private fun collection(item: JFItem) = MediaCollection(
        id = item.Id,
        title = item.Name ?: "Collection",
        summary = item.Overview,
        thumbPath = imageTag(item, "Primary"),
        artPath = imageTag(item, "Backdrop"),
        childCount = item.ChildCount ?: item.RecursiveItemCount,
        sourceTitle = null,
    )

    // Epoch seconds the item was last played, for chronological Continue Watching.
    private fun lastPlayed(item: JFItem): Long? =
        item.UserData?.LastPlayedDate?.let {
            runCatching { java.time.Instant.parse(it).epochSecond }.getOrNull()
        }

    private fun playCount(item: JFItem): Int? =
        item.UserData?.PlayCount ?: if (item.UserData?.Played == true) 1 else null

    private fun viewedLeafCount(item: JFItem): Int? {
        val leaf = item.ChildCount ?: item.RecursiveItemCount ?: return null
        item.UserData?.UnplayedItemCount?.let { return (leaf - it).coerceAtLeast(0) }
        if (item.UserData?.Played == true) return leaf
        return null
    }

    private fun movie(item: JFItem) = PlexMovie(
        id = item.Id, ratingKey = item.Id, title = item.Name ?: "Untitled",
        year = item.ProductionYear, summary = item.Overview,
        contentRating = item.OfficialRating, studio = item.Studios?.firstOrNull()?.Name,
        audienceRating = item.CommunityRating, criticRating = null,
        durationMillis = item.RunTimeTicks?.let { (it / 10_000).toInt() },
        viewOffsetMillis = item.UserData?.PlaybackPositionTicks?.let { (it / 10_000).toInt() },
        viewCount = playCount(item),
        thumbPath = imageTag(item, "Primary"), artPath = imageTag(item, "Backdrop"),
        partKey = null, addedAt = null,
        genres = item.Genres ?: emptyList(),
        lastViewedAt = lastPlayed(item),
    )

    private fun show(item: JFItem) = PlexShow(
        id = item.Id, ratingKey = item.Id, title = item.Name ?: "Untitled",
        year = item.ProductionYear, summary = item.Overview,
        contentRating = item.OfficialRating,
        audienceRating = item.CommunityRating, criticRating = null,
        thumbPath = imageTag(item, "Primary"), artPath = imageTag(item, "Backdrop"),
        childCount = item.ChildCount, leafCount = item.RecursiveItemCount,
        viewedLeafCount = viewedLeafCount(item), addedAt = null,
        genres = item.Genres ?: emptyList(), studio = item.Studios?.firstOrNull()?.Name,
        lastViewedAt = lastPlayed(item),
    )

    private fun episode(item: JFItem) = PlexEpisode(
        id = item.Id, ratingKey = item.Id, title = item.Name ?: "Episode",
        summary = item.Overview, index = item.IndexNumber, parentIndex = item.ParentIndexNumber,
        durationMillis = item.RunTimeTicks?.let { (it / 10_000).toInt() },
        viewOffsetMillis = item.UserData?.PlaybackPositionTicks?.let { (it / 10_000).toInt() },
        viewCount = playCount(item),
        thumbPath = imageTag(item, "Primary"), artPath = imageTag(item, "Backdrop"),
        grandparentTitle = item.SeriesName, grandparentRatingKey = item.SeriesId,
        grandparentThumbPath = item.SeriesId?.let { "$it|Primary" },
        parentTitle = item.SeasonName, parentRatingKey = item.SeasonId,
        partKey = null, addedAt = null,
        lastViewedAt = lastPlayed(item),
    )
}

@kotlinx.serialization.Serializable
private data class JFAuthRequest(val Username: String, val Pw: String)
