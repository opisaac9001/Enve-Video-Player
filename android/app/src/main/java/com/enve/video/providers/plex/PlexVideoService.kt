package com.enve.video.providers.plex

import android.os.Build
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.providers.MediaCollection
import com.enve.video.data.prefs.PlaybackQuality
import java.net.URLEncoder
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

@Singleton
class PlexVideoService @Inject constructor(
    private val authStore: PlexAuthStore,
    private val prefs: com.enve.video.data.prefs.PreferencesManager,
    private val plexService: PlexService,
    private val connectionStore: com.enve.video.core.connections.ConnectionStore,
) {
    data class ActiveConnection(
        val serverUrl: String,
        val token: String,
        val machineIdentifier: String? = null,
        val connectionId: String? = null,
    ) {
        val sourceKey: String get() = connectionId ?: "legacy"
    }

    private val playbackParts = ConcurrentHashMap<String, Pair<String, Int?>>()
    private val transcodeSessions = ConcurrentHashMap<String, String>()
    private val playbackPreparation = Mutex()

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
    private val appName = "Enve Video Player"

    // Re-resolve moved servers after connection failures; HTTP errors do not trigger a rebase.
    private suspend fun perform(connection: ActiveConnection, request: Request): okhttp3.Response =
        withContext(Dispatchers.IO) {
            try {
                InsecureHttp.client.newCall(request).execute()
            } catch (e: java.io.IOException) {
                val newBase = reresolve(connection) ?: throw e
                val rebuilt = rebaseRequest(request, newBase) ?: throw e
                InsecureHttp.client.newCall(rebuilt).execute()
            }
        }

    private suspend fun reresolve(connection: ActiveConnection): String? {
        val machineId = connection.machineIdentifier ?: return null
        val servers = plexService.resolveAllServers(connection.token).getOrNull() ?: return null
        val match = servers.firstOrNull { it.machineIdentifier == machineId } ?: return null
        connection.connectionId?.let { connectionStore.updateUrl(it, match.url) }
        return match.url
    }

    private fun rebaseRequest(request: Request, newBase: String): Request? {
        val baseUrl = newBase.toHttpUrlOrNull() ?: return null
        val newUrl = request.url.newBuilder()
            .scheme(baseUrl.scheme).host(baseUrl.host).port(baseUrl.port).build()
        return request.newBuilder().url(newUrl).build()
    }

    private fun buildUrl(connection: ActiveConnection, path: String, query: Map<String, String>): String {
        val base = connection.serverUrl.trimEnd('/') + path
        val params = (query + mapOf("X-Plex-Token" to connection.token))
            .entries.joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
        return "$base?$params"
    }

    private fun request(connection: ActiveConnection, path: String, query: Map<String, String> = emptyMap()): Request =
        Request.Builder()
            .url(buildUrl(connection, path, query))
            .get()
            .header("Accept", "application/json")
            .header("X-Plex-Product", appName)
            .header("X-Plex-Version", "1.0")
            .header("X-Plex-Platform", "Android")
            .header("X-Plex-Platform-Version", Build.VERSION.RELEASE ?: "")
            .header("X-Plex-Device", Build.MODEL ?: "Android")
            .header("X-Plex-Device-Name", Build.MODEL ?: "Android")
            .header("X-Plex-Client-Identifier", authStore.clientIdentifier)
            .build()

    // Body read + JSON decode stay on Dispatchers.IO; callers run on Main.
    private suspend fun fetchMetadata(
        connection: ActiveConnection,
        path: String,
        query: Map<String, String> = emptyMap(),
    ): List<PlexMetadataDTO> = withContext(Dispatchers.IO) {
        perform(connection, request(connection, path, query)).use {
            if (!it.isSuccessful) error("Plex HTTP ${it.code} for $path")
            val body = it.body?.string() ?: error("Empty body for $path")
            json.decodeFromString<PlexMediaContainerEnvelope>(body).MediaContainer.Metadata ?: emptyList()
        }
    }

    // MARK: - Libraries & hubs

    suspend fun fetchLibraries(connection: ActiveConnection): List<PlexLibrary> = withContext(Dispatchers.IO) {
        perform(connection, request(connection, "/library/sections")).use {
            if (!it.isSuccessful) error("Plex HTTP ${it.code} for /library/sections")
            val body = it.body?.string() ?: error("Empty body")
            val dirs = json.decodeFromString<PlexMediaContainerEnvelope>(body).MediaContainer.Directory ?: emptyList()
            dirs.mapNotNull { dir ->
                val key = dir.key ?: return@mapNotNull null
                val title = dir.title ?: return@mapNotNull null
                val kind = when (dir.type) {
                    "movie" -> PlexLibraryKind.MOVIE
                    "show" -> PlexLibraryKind.SHOW
                    "artist" -> PlexLibraryKind.MUSIC
                    "photo" -> PlexLibraryKind.PHOTO
                    else -> return@mapNotNull null
                }
                PlexLibrary(key, title, kind, dir.art, dir.thumb, dir.count)
            }
        }
    }

    suspend fun fetchOnDeck(connection: ActiveConnection, limit: Int = 20): List<PlexHubItem> =
        fetchMetadata(connection, "/library/onDeck", mapOf("X-Plex-Container-Size" to "$limit"))
            .mapNotNull { hubItem(it) }

    suspend fun fetchLibraryOnDeck(connection: ActiveConnection, libraryId: String, limit: Int = 20): List<PlexHubItem> =
        fetchMetadata(
            connection,
            "/library/sections/$libraryId/onDeck",
            mapOf("X-Plex-Container-Size" to "$limit"),
        ).mapNotNull { hubItem(it) }

    // Per-section, not the global feed: on servers with music/audiobook
    // libraries the global /library/recentlyAdded window is all albums and
    // video items never surface.
    suspend fun fetchRecentlyAdded(connection: ActiveConnection, libraryId: String, limit: Int = 30): List<PlexHubItem> =
        fetchMetadata(
            connection,
            "/library/sections/$libraryId/recentlyAdded",
            mapOf("X-Plex-Container-Size" to "$limit"),
        ).mapNotNull { hubItem(it) }

    suspend fun fetchAllItems(
        connection: ActiveConnection,
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int,
    ): List<PlexHubItem> {
        val query = buildMap {
            put("type", library.kind.plexTypeCode)
            put("sort", "${sort.plexFieldKey}:${direction.plexSuffix}")
            put("X-Plex-Container-Start", "$offset")
            put("X-Plex-Container-Size", "$limit")
            if (genreKey != null) put("genre", genreKey)
        }
        return fetchMetadata(connection, "/library/sections/${library.id}/all", query)
            .mapNotNull { hubItem(it) }
    }

    suspend fun fetchGenres(connection: ActiveConnection, library: PlexLibrary): List<PlexGenre> =
        withContext(Dispatchers.IO) {
            perform(connection, request(connection, "/library/sections/${library.id}/genre")).use {
                if (!it.isSuccessful) return@withContext emptyList()
                val body = it.body?.string() ?: return@withContext emptyList()
                val dirs = json.decodeFromString<PlexMediaContainerEnvelope>(body).MediaContainer.Directory
                    ?: emptyList()
                dirs.mapNotNull { dir ->
                    val key = dir.key ?: return@mapNotNull null
                    val title = dir.title ?: return@mapNotNull null
                    PlexGenre(key, title)
                }
            }
        }

    suspend fun fetchCollections(connection: ActiveConnection, limit: Int = 100): List<MediaCollection> = coroutineScope {
        val videoLibraries = fetchLibraries(connection).filter { it.kind.isVideo }
        videoLibraries.map { library ->
            async {
                runCatching {
                    fetchMetadata(
                        connection = connection,
                        path = "/library/sections/${library.id}/collections",
                        query = mapOf("X-Plex-Container-Start" to "0", "X-Plex-Container-Size" to "$limit"),
                    ).mapNotNull { collection(it, library.title) }
                }.getOrDefault(emptyList())
            }
        }.awaitAll()
            .flatten()
            .distinctBy { it.id }
            .sortedBy { it.title.lowercase() }
            .take(limit)
    }

    suspend fun fetchCollectionItems(
        connection: ActiveConnection,
        collectionId: String,
        offset: Int,
        limit: Int,
    ): List<PlexHubItem> {
        val query = mapOf("X-Plex-Container-Start" to "$offset", "X-Plex-Container-Size" to "$limit")
        val items = runCatching {
            fetchMetadata(connection, "/library/collections/$collectionId/children", query)
        }.getOrElse {
            fetchMetadata(connection, "/library/metadata/$collectionId/children", query)
        }
        return items.mapNotNull { hubItem(it) }
    }

    suspend fun fetchSeasons(connection: ActiveConnection, showRatingKey: String): List<PlexSeason> =
        fetchMetadata(connection, "/library/metadata/$showRatingKey/children").mapNotNull { season(it) }

    suspend fun fetchEpisodes(connection: ActiveConnection, seasonRatingKey: String): List<PlexEpisode> =
        fetchMetadata(connection, "/library/metadata/$seasonRatingKey/children").mapNotNull { episode(it) }

    suspend fun fetchAllEpisodes(connection: ActiveConnection, showRatingKey: String): List<PlexEpisode> =
        fetchMetadata(connection, "/library/metadata/$showRatingKey/allLeaves").mapNotNull { episode(it) }

    suspend fun search(connection: ActiveConnection, query: String, limit: Int = 30): List<PlexHubItem> {
        val trimmed = query.trim()
        if (trimmed.isEmpty()) return emptyList()
        return withContext(Dispatchers.IO) {
            perform(connection, request(connection, "/hubs/search", mapOf("query" to trimmed, "limit" to "$limit"))).use {
                if (!it.isSuccessful) error("Plex search HTTP ${it.code}")
                val body = it.body?.string() ?: error("Empty search body")
                val hubs = json.decodeFromString<PlexHubsSearchEnvelope>(body).MediaContainer.Hub ?: emptyList()
                val kept = setOf("movie", "show", "episode")
                hubs.filter { hub -> hub.type in kept }
                    .flatMap { hub -> hub.Metadata ?: emptyList() }
                    .mapNotNull { dto -> hubItem(dto) }
            }
        }
    }

    suspend fun fetchHubItem(connection: ActiveConnection, ratingKey: String): PlexHubItem? =
        fetchMetadata(connection, "/library/metadata/$ratingKey").firstNotNullOfOrNull { hubItem(it) }

    // MARK: - Playback

    suspend fun fetchFullMetadata(
        connection: ActiveConnection,
        ratingKey: String,
        includeNextEpisode: Boolean,
    ): PlexFullMetadata? {
        val dto = fetchMetadata(
            connection, "/library/metadata/$ratingKey",
            mapOf("includeMarkers" to "1", "includeChapters" to "1"),
        ).firstOrNull() ?: return null

        val part = dto.Media?.firstOrNull()?.Part?.firstOrNull()
        playbackParts[connection.sourceKey] = ratingKey to part?.id
        val streams = part?.Stream ?: emptyList()
        val audio = streams.filter { it.streamType == 2 }.mapNotNull { s ->
            val id = s.id ?: return@mapNotNull null
            PlexVideoStream(id, true, s.default ?: false, s.selected ?: false,
                s.extendedDisplayTitle ?: s.displayTitle ?: s.language ?: "Audio",
                language = s.language)
        }
        val subs = streams.filter { it.streamType == 3 }.mapNotNull { s ->
            val id = s.id ?: return@mapNotNull null
            PlexVideoStream(id, false, s.default ?: false, s.selected ?: false,
                s.extendedDisplayTitle ?: s.displayTitle ?: s.language ?: "Subtitle",
                language = s.language)
        }
        val markers = (dto.Marker ?: emptyList()).mapNotNull { m ->
            val start = m.startTimeOffset ?: return@mapNotNull null
            val end = m.endTimeOffset ?: return@mapNotNull null
            val kind = when (m.type) {
                "intro" -> PlexMarkerKind.INTRO
                "credits" -> PlexMarkerKind.CREDITS
                else -> return@mapNotNull null
            }
            PlexMarker(kind, start, end)
        }
        val chapters = (dto.Chapter ?: emptyList()).mapIndexedNotNull { idx, c ->
            val start = c.startTimeOffset ?: return@mapIndexedNotNull null
            val end = c.endTimeOffset ?: return@mapIndexedNotNull null
            PlexChapter(c.index ?: idx, c.tag?.ifEmpty { null } ?: "Chapter ${idx + 1}", start, end)
        }

        // Adjacent episodes via /allLeaves, matching iOS fetchAdjacentEpisodes.
        var nextEpisode: PlexEpisode? = null
        var previousEpisode: PlexEpisode? = null
        if (includeNextEpisode && dto.type == "episode") {
            val showKey = dto.grandparentRatingKey
            if (showKey != null) {
                val leaves = runCatching {
                    fetchMetadata(connection, "/library/metadata/$showKey/allLeaves").mapNotNull { episode(it) }
                }.getOrDefault(emptyList())
                val idx = leaves.indexOfFirst { it.ratingKey == ratingKey }
                if (idx > 0) previousEpisode = leaves[idx - 1]
                if (idx >= 0 && idx + 1 < leaves.size) nextEpisode = leaves[idx + 1]
            }
        }

        val media = dto.Media?.firstOrNull()
        val bifPartID = media?.Part?.firstOrNull()?.takeIf { it.indexes == "sd" }?.id
        return PlexFullMetadata(
            ratingKey = dto.ratingKey ?: ratingKey,
            durationMillis = dto.duration ?: 0,
            viewOffsetMillis = dto.viewOffset ?: 0,
            audioStreams = audio,
            subtitleStreams = subs,
            markers = markers,
            chapters = chapters,
            nextEpisode = nextEpisode,
            previousEpisode = previousEpisode,
            genres = dto.Genre?.mapNotNull { it.tag } ?: emptyList(),
            directors = dto.Director?.mapNotNull { it.tag } ?: emptyList(),
            writers = dto.Writer?.mapNotNull { it.tag } ?: emptyList(),
            cast = dto.Role?.mapNotNull { r -> r.tag?.let { PlexCastMember(it, r.role, r.thumb) } } ?: emptyList(),
            studio = dto.studio,
            contentRating = dto.contentRating,
            audienceRating = dto.audienceRating,
            criticRating = dto.rating,
            videoResolution = media?.videoResolution,
            container = media?.container ?: media?.Part?.firstOrNull()?.container,
            bitrateKbps = media?.bitrate,
            bifPartID = bifPartID,
            artworkPath = if (dto.type == "episode") dto.grandparentThumb ?: dto.thumb else dto.thumb ?: dto.art,
        )
    }

    // Direct URL of the part's BIF trickplay index (header + JPEG frames).
    fun bifUrl(connection: ActiveConnection, partID: Int): String =
        connection.serverUrl.trimEnd('/')
            .plus("/library/parts/$partID/indexes/sd")
            .toHttpUrlOrNull()!!.newBuilder()
            .addQueryParameter("X-Plex-Token", connection.token)
            .build().toString()

    // Part selection and session replacement must finish in the order requested.
    suspend fun preparePlaybackUrl(
        connection: ActiveConnection,
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        subtitleOffsetMillis: Int = 0,
    ): String = playbackPreparation.withLock {
        if (playbackParts[connection.sourceKey]?.first != ratingKey) {
            fetchFullMetadata(connection, ratingKey, includeNextEpisode = false)
        }
        val partID = playbackParts[connection.sourceKey]?.takeIf { it.first == ratingKey }?.second
            ?: error("The selected video version is unavailable.")
        selectStreams(connection, partID, audioStreamId, subtitleStreamId ?: 0)
        stopTranscodeSession(connection)
        val url = playbackUrl(connection, ratingKey, offsetMillis, audioStreamId, subtitleStreamId, subtitleOffsetMillis)
        // PMS replays its cached stream choice on start unless a decision for the new selection lands first.
        val decision = url.replaceFirst("/transcode/universal/start.m3u8?", "/transcode/universal/decision?")
        requireSuccess(connection, Request.Builder().url(decision).get().build())
        url
    }

    // subtitleStreamId 0 clears the part's subtitle selection.
    suspend fun selectStreams(connection: ActiveConnection, partID: Int, audioStreamId: Int?, subtitleStreamId: Int) {
        val query = buildMap {
            if (audioStreamId != null) put("audioStreamID", "$audioStreamId")
            put("subtitleStreamID", "$subtitleStreamId")
        }
        // PMS decides from the part's stored selection, not subtitleStreamID in the transcode URL.
        requireSuccess(
            connection,
            request(connection, "/library/parts/$partID", query).newBuilder().put(ByteArray(0).toRequestBody()).build(),
        )
    }

    private suspend fun requireSuccess(connection: ActiveConnection, request: Request) {
        perform(connection, request).use {
            if (!it.isSuccessful) error("Plex HTTP ${it.code} for ${request.url.encodedPath}")
        }
    }

    // Universal transcoding requires the metadata path rather than the part path.
    fun playbackUrl(
        connection: ActiveConnection,
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int? = null,
        subtitleStreamId: Int? = null,
        subtitleOffsetMillis: Int = 0,
    ): String {
        val quality = prefs.qualityBlocking()
        val forceVideoTranscode = quality.maxBitrateKbps > 0
        val session = UUID.randomUUID().toString()
        transcodeSessions[connection.sourceKey] = session
        val query = buildMap {
            put("path", "/library/metadata/$ratingKey")
            put("mediaIndex", "0")
            put("partIndex", "0")
            put("protocol", "hls")
            put("fastSeek", "1")
            put("directPlay", "0")
            put("directStream", if (forceVideoTranscode) "0" else "1")
            put("directStreamAudio", "1")
            put("subtitles", if (subtitleStreamId == null) "none" else "burn")
            put("advancedSubtitles", "burn")
            put("subtitleSize", "100")
            put("audioBoost", "100")
            put("location", "lan")
            put("offset", "${offsetMillis / 1000}")
            put("videoQuality", "100")
            // Auto/Original send no caps — let the server serve native resolution.
            if (quality.maxBitrateKbps > 0) {
                put("videoResolution", quality.videoResolution)
                put("maxVideoBitrate", "${quality.maxBitrateKbps}")
            }
            // Constrain HLS audio to codecs this device can decode (AAC native;
            // AC3/EAC3 via the FFmpeg extension) so the server never direct-
            // stream-copies TrueHD/DTS into the TS segments. One directive per
            // codec, '+'-joined — the syntax other third-party clients use.
            put(
                "X-Plex-Client-Profile-Extra",
                listOf("aac", "ac3", "eac3").joinToString("+") {
                    "add-transcode-target-audio-codec(type=videoProfile&context=streaming&protocol=hls&audioCodec=$it)"
                },
            )
            put("session", session)
            // PMS answers 400 when an item it is already serving restarts under a new session identifier.
            put("X-Plex-Session-Identifier", authStore.clientIdentifier)
            put("X-Plex-Product", appName)
            put("X-Plex-Version", "1.0")
            put("X-Plex-Platform", "Android")
            put("X-Plex-Device", Build.MODEL ?: "Android")
            put("X-Plex-Device-Name", Build.MODEL ?: "Android")
            put("X-Plex-Client-Identifier", authStore.clientIdentifier)
            if (audioStreamId != null) put("audioStreamID", "$audioStreamId")
            if (subtitleOffsetMillis != 0) put("subtitleOffset", "$subtitleOffsetMillis")
        }
        return buildUrl(connection, "/video/:/transcode/universal/start.m3u8", query)
    }

    fun currentQuality(): PlaybackQuality = prefs.qualityBlocking()

    // Prefers the original Part file (a single byte-stream the OS fetches with
    // real progress); falls back to a transcoded MP4 when no part key exists.
    fun downloadInfo(connection: ActiveConnection, ratingKey: String, partKey: String?): Pair<String, String>? {
        if (!partKey.isNullOrEmpty()) {
            val path = if (partKey.startsWith("/")) partKey else "/$partKey"
            val ext = partKey.substringAfterLast('.', "mp4").ifEmpty { "mp4" }
            val url = buildUrl(connection, path, mapOf("download" to "1"))
            return url to ext
        }
        val dlQuality = prefs.cachedDownloadQuality
        val url = buildUrl(connection, "/video/:/transcode/universal/start.mp4", buildMap {
            put("path", "/library/metadata/$ratingKey")
            put("mediaIndex", "0"); put("partIndex", "0"); put("protocol", "http")
            put("directPlay", "0"); put("directStream", "0"); put("offset", "0")
            put("videoQuality", "100"); put("session", "enve-dl-$ratingKey")
            put("X-Plex-Client-Identifier", authStore.clientIdentifier)
            if (dlQuality.maxBitrateKbps > 0) {
                put("videoResolution", dlQuality.videoResolution)
                put("maxVideoBitrate", "${dlQuality.maxBitrateKbps}")
            }
        })
        return url to "mp4"
    }

    // Sidecar subtitle files to download next to the video. Embedded subtitle
    // streams carry no `key` and are skipped — they live inside the media file.
    suspend fun externalSubtitles(connection: ActiveConnection, ratingKey: String): List<com.enve.video.core.providers.SidecarSubtitle> {
        val dto = runCatching { fetchMetadata(connection, "/library/metadata/$ratingKey").firstOrNull() }.getOrNull()
            ?: return emptyList()
        val streams = dto.Media?.firstOrNull()?.Part?.firstOrNull()?.Stream ?: return emptyList()
        return streams.filter { it.streamType == 3 && !it.key.isNullOrEmpty() }.map { s ->
            val path = if (s.key!!.startsWith("/")) s.key else "/${s.key}"
            com.enve.video.core.providers.SidecarSubtitle(
                url = buildUrl(connection, path, mapOf("download" to "1")),
                ext = subtitleExtension(s.format, s.codec),
                language = s.language,
                displayTitle = s.extendedDisplayTitle ?: s.displayTitle ?: s.language ?: "Subtitle",
                isForced = s.forced ?: false,
            )
        }
    }

    private fun subtitleExtension(format: String?, codec: String?): String =
        when ((format ?: codec ?: "srt").lowercase()) {
            "subrip", "srt" -> "srt"
            "ass", "ssa" -> "ass"
            "webvtt", "vtt" -> "vtt"
            "" -> "srt"
            else -> (format ?: codec ?: "srt").lowercase()
        }

    fun activeTranscodeSessionId(connection: ActiveConnection): String? = transcodeSessions[connection.sourceKey]

    // Extends the universal-transcode session's idle TTL so a paused stream can resume.
    suspend fun pingTranscodeSession(connection: ActiveConnection) {
        val sessionId = activeTranscodeSessionId(connection) ?: return
        withContext(Dispatchers.IO) {
            runCatching {
                perform(connection, request(connection, "/video/:/transcode/universal/ping", mapOf("session" to sessionId))).close()
            }
        }
    }

    // Stop the captured session without removing ownership of a newer one.
    suspend fun stopTranscodeSession(
        connection: ActiveConnection,
        sessionId: String? = activeTranscodeSessionId(connection),
    ) {
        if (sessionId == null) return
        transcodeSessions.remove(connection.sourceKey, sessionId)
        withContext(Dispatchers.IO) {
            runCatching {
                perform(connection, request(connection, "/video/:/transcode/universal/stop", mapOf("session" to sessionId))).close()
            }
        }
    }

    suspend fun refreshLibrary(connection: ActiveConnection, sectionId: String) = fireRefresh(connection, "/library/sections/$sectionId/refresh")

    suspend fun refreshAllLibraries(connection: ActiveConnection) = fireRefresh(connection, "/library/sections/all/refresh")

    private suspend fun fireRefresh(connection: ActiveConnection, path: String) {
        withContext(Dispatchers.IO) {
            perform(connection, request(connection, path)).use {
                if (!it.isSuccessful) error("Plex scan HTTP ${it.code}")
            }
        }
    }

    suspend fun reportTimeline(
        connection: ActiveConnection,
        ratingKey: String,
        state: String,
        offsetMillis: Int,
        durationMillis: Int?,
    ) {
        withContext(Dispatchers.IO) {
            val query = buildMap {
                put("ratingKey", ratingKey)
                put("key", "/library/metadata/$ratingKey")
                put("state", state)
                put("time", "$offsetMillis")
                if (durationMillis != null) put("duration", "$durationMillis")
            }
            runCatching {
                perform(connection, Request.Builder().url(buildUrl(connection, "/:/timeline", query)).get()
                    .header("X-Plex-Client-Identifier", authStore.clientIdentifier)
                    .build()).close()
            }
        }
    }

    // MARK: - Images

    fun transcodedImageURL(connection: ActiveConnection, path: String, width: Int, height: Int): String? {
        val url = connection.serverUrl.trimEnd('/')
            .plus("/photo/:/transcode").toHttpUrlOrNull()?.newBuilder()
            ?.addQueryParameter("url", path)
            ?.addQueryParameter("width", "$width")
            ?.addQueryParameter("height", "$height")
            ?.addQueryParameter("minSize", "1")
            ?.addQueryParameter("upscale", "1")
            ?.addQueryParameter("X-Plex-Token", connection.token)
        return url?.build()?.toString()
    }

    // MARK: - Watch state

    suspend fun setWatched(connection: ActiveConnection, ratingKey: String) = scrobble(connection, ratingKey, "/:/scrobble")

    suspend fun setUnwatched(connection: ActiveConnection, ratingKey: String) = scrobble(connection, ratingKey, "/:/unscrobble")

    private suspend fun scrobble(connection: ActiveConnection, ratingKey: String, path: String) {
        withContext(Dispatchers.IO) {
            val url = buildUrl(
                connection, path,
                mapOf("key" to ratingKey, "identifier" to "com.plexapp.plugins.library"),
            )
            runCatching {
                perform(connection, Request.Builder().url(url).get()
                    .header("X-Plex-Client-Identifier", authStore.clientIdentifier)
                    .build()).close()
            }
        }
    }

    // MARK: - DTO → model conversions (same rules as iOS)

    fun hubItem(dto: PlexMetadataDTO): PlexHubItem? = when (dto.type) {
        "movie" -> movie(dto)?.let { PlexHubItem.Movie(it) }
        "episode" -> episode(dto)?.let { PlexHubItem.Episode(it) }
        "show" -> show(dto)?.let { PlexHubItem.Show(it) }
        "season" -> {
            // recentlyAdded returns seasons for TV libraries — promote to the
            // parent show so the hub renders a show card.
            val parentKey = dto.parentRatingKey
            val parentTitle = dto.parentTitle
            if (parentKey == null || parentTitle == null) null
            else PlexHubItem.Show(
                PlexShow(
                    id = parentKey, ratingKey = parentKey, title = parentTitle,
                    year = dto.year, summary = null, contentRating = dto.contentRating,
                    audienceRating = null, criticRating = null,
                    thumbPath = dto.parentThumb ?: dto.thumb, artPath = dto.art,
                    childCount = null, leafCount = dto.leafCount,
                    viewedLeafCount = dto.viewedLeafCount, addedAt = dto.addedAt,
                    studio = dto.studio,
                )
            )
        }
        else -> null
    }

    fun collection(dto: PlexMetadataDTO, sourceTitle: String?): MediaCollection? {
        val key = dto.ratingKey ?: dto.key ?: return null
        val title = dto.title ?: return null
        return MediaCollection(
            id = key,
            title = title,
            summary = dto.summary,
            thumbPath = dto.thumb ?: dto.art,
            artPath = dto.art,
            childCount = dto.childCount ?: dto.leafCount,
            sourceTitle = sourceTitle,
        )
    }

    fun movie(dto: PlexMetadataDTO): PlexMovie? {
        val key = dto.ratingKey ?: return null
        val title = dto.title ?: return null
        return PlexMovie(
            id = key, ratingKey = key, title = title,
            year = dto.year, summary = dto.summary,
            contentRating = dto.contentRating, studio = dto.studio,
            audienceRating = dto.audienceRating, criticRating = dto.rating,
            durationMillis = dto.duration, viewOffsetMillis = dto.viewOffset,
            viewCount = dto.viewCount,
            thumbPath = dto.thumb, artPath = dto.art,
            partKey = dto.Media?.firstOrNull()?.Part?.firstOrNull()?.key,
            addedAt = dto.addedAt,
            genres = dto.Genre?.mapNotNull { it.tag } ?: emptyList(),
            directors = dto.Director?.mapNotNull { it.tag } ?: emptyList(),
            writers = dto.Writer?.mapNotNull { it.tag } ?: emptyList(),
            lastViewedAt = dto.lastViewedAt,
            librarySectionID = dto.librarySectionID?.toString(),
        )
    }

    fun show(dto: PlexMetadataDTO): PlexShow? {
        val key = dto.ratingKey ?: return null
        val title = dto.title ?: return null
        return PlexShow(
            id = key, ratingKey = key, title = title,
            year = dto.year, summary = dto.summary,
            contentRating = dto.contentRating,
            audienceRating = dto.audienceRating, criticRating = dto.rating,
            thumbPath = dto.thumb, artPath = dto.art,
            childCount = dto.childCount, leafCount = dto.leafCount,
            viewedLeafCount = dto.viewedLeafCount, addedAt = dto.addedAt,
            genres = dto.Genre?.mapNotNull { it.tag } ?: emptyList(),
            studio = dto.studio,
            lastViewedAt = dto.lastViewedAt,
            librarySectionID = dto.librarySectionID?.toString(),
        )
    }

    fun season(dto: PlexMetadataDTO): PlexSeason? {
        val key = dto.ratingKey ?: return null
        val title = dto.title ?: return null
        return PlexSeason(
            id = key, ratingKey = key, title = title,
            index = dto.index, leafCount = dto.leafCount,
            viewedLeafCount = dto.viewedLeafCount,
            thumbPath = dto.thumb, artPath = dto.art,
            parentRatingKey = dto.parentRatingKey, parentTitle = dto.parentTitle,
        )
    }

    fun episode(dto: PlexMetadataDTO): PlexEpisode? {
        val key = dto.ratingKey ?: return null
        val title = dto.title ?: return null
        return PlexEpisode(
            id = key, ratingKey = key, title = title,
            summary = dto.summary, index = dto.index, parentIndex = dto.parentIndex,
            durationMillis = dto.duration, viewOffsetMillis = dto.viewOffset,
            viewCount = dto.viewCount,
            thumbPath = dto.thumb, artPath = dto.art,
            grandparentTitle = dto.grandparentTitle,
            grandparentRatingKey = dto.grandparentRatingKey,
            grandparentThumbPath = dto.grandparentThumb,
            parentTitle = dto.parentTitle,
            parentRatingKey = dto.parentRatingKey,
            partKey = dto.Media?.firstOrNull()?.Part?.firstOrNull()?.key,
            addedAt = dto.addedAt,
            lastViewedAt = dto.lastViewedAt,
            librarySectionID = dto.librarySectionID?.toString(),
        )
    }
}
