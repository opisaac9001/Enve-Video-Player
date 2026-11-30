package com.enve.video.providers.silo

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.OfflinePlaybackProgress
import com.enve.video.core.downloads.OfflineProgressIdentity
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.MediaDownloadRequest
import com.enve.video.core.providers.MediaPlaybackRequest
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.PlaybackStatus
import com.enve.video.core.providers.PlaybackSubtitle
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.plex.PlexCastMember
import com.enve.video.providers.plex.PlexChapter
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.providers.plex.PlexFullMetadata
import com.enve.video.providers.plex.PlexGenre
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.providers.plex.PlexLibrarySort
import com.enve.video.providers.plex.PlexMarker
import com.enve.video.providers.plex.PlexMarkerKind
import com.enve.video.providers.plex.PlexMediaVersion
import com.enve.video.providers.plex.PlexMovie
import com.enve.video.providers.plex.PlexSeason
import com.enve.video.providers.plex.PlexShow
import com.enve.video.providers.plex.PlexSortDirection
import com.enve.video.providers.plex.PlexVideoStream
import java.io.IOException
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.JsonObject
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

// Silo native API v2 provider: v2 auth with rotating refresh, household
// profiles with PIN proof, cursor browsing, and playback protocol v3.
class SiloMediaProvider(
    connection: ServerConnection,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
    private val prefs: PreferencesManager,
) : MediaProvider {

    private var connection: ServerConnection = connection
    override val connectionId: String = connection.id

    private val api = SiloApi(
        connectionId = connectionId,
        baseUrl = { this.connection.url },
        profileId = { this.connection.providerData["profileId"] },
        deviceId = { "enve-video-$connectionId" },
        vault = vault,
    )

    // seasonContentID → (seriesID, seasonNumber, seasonTitle), warmed by fetchSeasons.
    private val seasonContext = ConcurrentHashMap<String, Triple<String, Int, String>>()
    // Libraries whose catalog browses unscoped (movie + series), warmed by fetchLibraries.
    private val mixedLibraryIds = ConcurrentHashMap.newKeySet<String>()
    private val traversals = ConcurrentHashMap<String, CatalogTraversal>()

    override val supportsServerScan: Boolean
        get() = connection.providerData["role"] == "admin"
    override val supportsDownload: Boolean
        get() = connection.providerData["downloadAllowed"] == "true"

    val currentProfileId: String? get() = connection.providerData["profileId"]

    private suspend fun <T> get(
        serializer: KSerializer<T>,
        segments: List<String>,
        query: List<Pair<String, String>> = emptyList(),
        auth: SiloAuth = SiloAuth.PROFILE,
    ): T = decode(serializer, api.send("GET", api.url(segments, query), auth))

    private suspend fun <B, T> send(
        method: String,
        segments: List<String>,
        bodySerializer: KSerializer<B>,
        body: B,
        serializer: KSerializer<T>,
        auth: SiloAuth = SiloAuth.PROFILE,
    ): T = decode(serializer, api.send(method, api.url(segments), auth, siloJson.encodeToString(bodySerializer, body)))

    private suspend fun fire(method: String, segments: List<String>, auth: SiloAuth = SiloAuth.PROFILE, body: String? = null) {
        api.send(method, api.url(segments), auth, body)
    }

    private fun <T> decode(serializer: KSerializer<T>, response: SiloResponse): T = try {
        siloJson.decodeFromString(serializer, response.body)
    } catch (e: Exception) {
        throw SiloError.DecodingError(e)
    }

    // MARK: - Auth

    // Password sign-in; returns the account's profiles for selectProfile.
    suspend fun authenticate(username: String, password: String): List<SiloProfile> {
        val tokens = send(
            "POST", listOf("auth", "login"), SiloLoginRequest.serializer(), SiloLoginRequest(username, password),
            SiloTokenPair.serializer(), SiloAuth.NONE,
        )
        return adoptSession(tokens)
    }

    suspend fun nativeSignInProviders(): List<SiloAuthProvider> =
        get(SiloAuthProviderCollection.serializer(), listOf("auth", "providers"), auth = SiloAuth.NONE)
            .items.filter { it.mode == "oauth" && !it.nativeStartPath.isNullOrBlank() }

    // Builds the browser URL on the saved base and the state the callback must match.
    internal suspend fun beginNativeSignIn(provider: SiloAuthProvider): Pair<SiloOAuth.Pending, String> {
        val serverId = get(SiloServerIdentity.serializer(), listOf("system", "identity"), auth = SiloAuth.NONE).serverId
        val pending = SiloOAuth.Pending(connection.url.trim().trimEnd('/'), serverId, SiloOAuth.newSecret(), SiloOAuth.newSecret())
        // Appended to the saved base so a reverse-proxy prefix is kept; never another origin.
        val start = (pending.baseUrl + "/" + provider.nativeStartPath.orEmpty().trimStart('/')).toHttpUrlOrNull()
            ?: throw SiloError.InvalidUrl
        val url = start.newBuilder()
            .addQueryParameter("code_challenge", SiloOAuth.challenge(pending.verifier))
            .addQueryParameter("code_challenge_method", "S256")
            .addQueryParameter("app_state", pending.state)
            .build()
        return pending to url.toString()
    }

    // Redeems a validated callback at the saved server base only.
    internal suspend fun completeNativeSignIn(pending: SiloOAuth.Pending, callback: String): List<SiloProfile> {
        val code = SiloOAuth.validateCallback(callback, pending)
        val tokens = send(
            "POST", listOf("auth", "oauth", "complete"), SiloOAuthCompleteRequest.serializer(),
            SiloOAuthCompleteRequest(code, pending.verifier), SiloTokenPair.serializer(), SiloAuth.NONE,
        )
        return adoptSession(tokens)
    }

    private suspend fun adoptSession(tokens: SiloTokenPair): List<SiloProfile> {
        api.storeTokens(tokens)
        val user = tokens.user ?: fetchCurrentUser()
        applyAccount(user)
        if (user.passwordChangeRequired) throw SiloError.PasswordChangeRequired
        return fetchProfiles().ifEmpty { throw SiloError.MissingProfile }
    }

    suspend fun fetchCurrentUser(): SiloUser {
        val user = get(SiloUser.serializer(), listOf("account", "me"), auth = SiloAuth.ACCOUNT)
        applyAccount(user)
        return user
    }

    private suspend fun applyAccount(user: SiloUser) {
        connection = connection.copy(
            username = user.username,
            userId = user.id,
            providerData = connection.providerData + mapOf("role" to user.role, "downloadAllowed" to user.downloadAllowed.toString()),
        )
        connectionStore.update(connection)
    }

    suspend fun fetchProfiles(): List<SiloProfile> =
        get(SiloProfileCollection.serializer(), listOf("profiles"), auth = SiloAuth.ACCOUNT).items

    // PIN profiles prove the PIN once; the returned token rides X-Profile-Token.
    // A wrong PIN is a 200 with valid=false; checks are never replayed.
    suspend fun selectProfile(profile: SiloProfile, pin: String?) {
        if (profile.hasPIN) {
            if (pin.isNullOrEmpty()) throw SiloError.InvalidPin
            val result = try {
                send(
                    "POST", listOf("profiles", profile.id, "verify-pin"), SiloPinCheck.serializer(), SiloPinCheck(pin),
                    SiloProfileVerification.serializer(), SiloAuth.ACCOUNT,
                )
            } catch (e: SiloError.Problem) {
                if (e.id == "rate_limited") throw SiloError.PinLocked(e.retryAfterSeconds)
                throw e
            }
            val token = result.profileToken
            if (!result.valid || token.isNullOrEmpty()) throw SiloError.InvalidPin
            vault.setProfileToken(connectionId, token)
        } else {
            vault.setProfileToken(connectionId, null)
        }
        playbackLock.withLock { active.clear() }
        connection = connection.copy(
            providerData = connection.providerData + mapOf("profileId" to profile.id, "profileName" to profile.name),
            isConnected = true,
        )
        connectionStore.update(connection)
    }

    // MARK: - Browsing

    override suspend fun fetchLibraries(): List<PlexLibrary> =
        get(SiloUserLibraryCollection.serializer(), listOf("user", "libraries")).items.mapNotNull { library ->
            val kind = library.type.siloLibraryKind ?: return@mapNotNull null
            if (library.type.contains("mixed", ignoreCase = true)) mixedLibraryIds += library.id
            PlexLibrary(
                id = library.id, title = library.name, kind = kind,
                artPath = library.posterURL, thumbPath = library.posterURL, itemCount = null,
            )
        }

    override suspend fun fetchOnDeck(limit: Int): List<PlexHubItem> {
        val section = get(SiloHomeSectionCollection.serializer(), listOf("home", "sections"), listOf("item_limit" to "1"))
            .sections.firstOrNull { it.sectionType == "continue_watching" } ?: return emptyList()
        return get(SiloHomeSection.serializer(), listOf("home", "sections", section.id, "items"), listOf("item_limit" to "$limit"))
            .items.mapNotNull(::hubItem)
    }

    override suspend fun fetchRecentlyAdded(limit: Int): List<PlexHubItem> =
        catalogPage(listOf("sort" to "-added_at"), 0, limit).mapNotNull(::hubItem)

    override suspend fun fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int,
    ): List<PlexHubItem> {
        val field = catalogSortField(sort) ?: throw SiloError.UnsupportedSort
        val query = buildList {
            add("library_id" to library.id)
            catalogTypeScope(library)?.let { add("type" to it) }
            genreKey?.let { add("genre" to it) }
            add("sort" to if (direction == PlexSortDirection.DESCENDING) "-$field" else field)
        }
        return catalogPage(query, offset, limit).mapNotNull(::hubItem)
    }

    override suspend fun fetchGenres(library: PlexLibrary): List<PlexGenre> =
        get(SiloCatalogFilters.serializer(), listOf("catalog", "filters"), buildList {
            add("library_id" to library.id)
            catalogTypeScope(library)?.let { add("type" to it) }
        }).genres.map { PlexGenre(it, it) }

    private fun catalogTypeScope(library: PlexLibrary): String? = when {
        library.id in mixedLibraryIds -> null
        library.kind == PlexLibraryKind.SHOW -> "series"
        else -> "movie"
    }

    // The app pages by offset; v2 pages by opaque cursor. Adjacent pages reuse
    // next_cursor, any other offset seeks within the traversal's window_cursor.
    private class CatalogTraversal {
        var windowCursor: String? = null
        val nextCursorAt = mutableMapOf<Int, String>()
        var endOffset: Int? = null
    }

    private suspend fun catalogPage(query: List<Pair<String, String>>, offset: Int, limit: Int): List<SiloCatalogItem> {
        val key = (query + ("limit" to "$limit")).joinToString("&") { (k, v) -> "$k=$v" }
        return try {
            catalogPage(key, query, offset, limit)
        } catch (e: SiloError.Problem) {
            if (e.id != "invalid_cursor") throw e
            traversals.remove(key)
            catalogPage(key, query, offset, limit)
        }
    }

    private suspend fun catalogPage(key: String, query: List<Pair<String, String>>, offset: Int, limit: Int): List<SiloCatalogItem> {
        val traversal = traversals.getOrPut(key) { CatalogTraversal() }
        traversal.endOffset?.let { if (offset >= it) return emptyList() }
        val paging = when {
            offset == 0 -> emptyList()
            traversal.nextCursorAt[offset] != null -> listOf("cursor" to traversal.nextCursorAt.getValue(offset))
            else -> {
                if (traversal.windowCursor == null) catalogPage(key, query, 0, limit)
                val window = traversal.windowCursor ?: return emptyList()
                listOf("cursor" to window, "seek" to "$offset")
            }
        }
        val page = get(SiloCatalogPage.serializer(), listOf("catalog"), query + ("limit" to "$limit") + paging)
        if (page.windowCursor.isNotEmpty()) traversal.windowCursor = page.windowCursor
        val next = offset + page.items.size
        val cursor = page.page.nextCursor
        if (page.page.hasMore && cursor != null) traversal.nextCursorAt[next] = cursor else traversal.endOffset = next
        return page.items
    }

    override suspend fun fetchSeasons(showRatingKey: String): List<PlexSeason> =
        get(SiloSeasonCollection.serializer(), listOf("catalog", "series", showRatingKey, "seasons")).items.map { season ->
            seasonContext[season.contentID] = Triple(showRatingKey, season.seasonNumber, season.title)
            PlexSeason(
                id = season.contentID, ratingKey = season.contentID, title = season.title,
                index = season.seasonNumber, leafCount = season.episodeCount,
                viewedLeafCount = season.userData?.watchedCount,
                thumbPath = season.posterURL, artPath = null,
                parentRatingKey = showRatingKey, parentTitle = null,
            )
        }

    override suspend fun fetchEpisodes(seasonRatingKey: String): List<PlexEpisode> {
        val (seriesId, seasonNumber, seasonTitle) = seasonContext[seasonRatingKey] ?: run {
            val detail = itemDetail(seasonRatingKey)
            Triple(detail.seriesID ?: throw SiloError.NoPlayableVersion, detail.seasonNumber ?: throw SiloError.NoPlayableVersion, detail.title)
        }
        return seasonEpisodes(seriesId, seasonNumber).map { episode(it, seriesId, seasonTitle) }
    }

    private suspend fun seasonEpisodes(seriesId: String, seasonNumber: Int): List<SiloEpisode> =
        get(SiloEpisodeCollection.serializer(), listOf("catalog", "series", seriesId, "seasons", "$seasonNumber", "episodes")).items

    override suspend fun fetchAllEpisodes(showRatingKey: String): List<PlexEpisode> =
        fetchSeasons(showRatingKey).flatMap { fetchEpisodes(it.ratingKey) }

    override suspend fun search(query: String, limit: Int): List<PlexHubItem> =
        get(SiloCatalogPage.serializer(), listOf("catalog"), listOf("q" to query, "limit" to "$limit")).items.mapNotNull(::hubItem)

    override suspend fun fetchItem(ratingKey: String): PlexHubItem? = try {
        hubItem(itemDetail(ratingKey))
    } catch (e: SiloError.Problem) {
        if (e.status == 404) null else throw e
    }

    override fun imageURL(path: String, width: Int, height: Int): String? = api.resolve(path)

    private suspend fun itemDetail(id: String): SiloItemDetail =
        get(SiloItemDetail.serializer(), listOf("catalog", "items", id))

    private suspend fun watchDetail(id: String): SiloWatchDetail =
        get(SiloWatchDetail.serializer(), listOf("watch", id))

    // MARK: - Detail

    // Subtitle menus come from the plan's inventory, which owns the combined ordinal space.
    override suspend fun fetchFullMetadata(ratingKey: String, includeNextEpisode: Boolean): PlexFullMetadata? = coroutineScope {
        val watchTask = async { watchDetail(ratingKey) }
        val detailTask = async { itemDetail(ratingKey) }
        val watch = watchTask.await()
        val detail = detailTask.await()
        val version = watch.versions.firstOrNull { it.fileID == watch.userData?.lastFileID } ?: watch.versions.firstOrNull()
        val neighbours = if (includeNextEpisode && watch.type == "episode") adjacentEpisodes(watch) else null to null
        PlexFullMetadata(
            ratingKey = watch.contentID,
            durationMillis = ((version?.durationSeconds ?: 0L) * 1000).toInt(),
            viewOffsetMillis = watch.userData?.takeUnless { it.played }?.positionSeconds?.let { (it * 1000).toInt() } ?: 0,
            audioStreams = version?.audioTracks.orEmpty().mapIndexed { idx, track ->
                PlexVideoStream(
                    id = idx, isAudio = true, isDefault = track.default,
                    isSelected = idx == version?.effectiveAudioTrackIndex,
                    displayTitle = track.title ?: track.language ?: track.codec ?: "Audio ${idx + 1}",
                    language = track.language, codec = track.codec,
                )
            },
            subtitleStreams = emptyList(),
            markers = markers(version),
            chapters = version?.chapters.orEmpty().map {
                PlexChapter(it.index, it.title, (it.startSeconds * 1000).toInt(), (it.endSeconds * 1000).toInt())
            },
            nextEpisode = neighbours.second,
            previousEpisode = neighbours.first,
            genres = detail.genres,
            directors = detail.crew.filter { it.job == "Director" }.map { it.name },
            writers = detail.crew.filter { it.job == "Writer" }.map { it.name },
            cast = detail.cast.map { PlexCastMember(it.name, it.character, it.photoURL) },
            studio = detail.studios.firstOrNull(),
            contentRating = detail.contentRating,
            audienceRating = detail.ratingTMDB ?: detail.ratingIMDB,
            criticRating = detail.ratingIMDB,
            videoResolution = version?.resolution,
            container = version?.container,
            bitrateKbps = version?.bitrate,
            mediaVersions = watch.versions.mapIndexed { idx, v -> PlexMediaVersion(v.fileID, versionLabel(idx, v)) },
            selectedMediaVersionId = version?.fileID,
            artworkPath = watch.posterURL ?: detail.posterURL,
        )
    }

    // (previous, next) across season boundaries, specials excluded.
    private suspend fun adjacentEpisodes(watch: SiloWatchDetail): Pair<PlexEpisode?, PlexEpisode?> {
        val seriesId = watch.seriesID ?: return null to null
        val seasonNumber = watch.seasonNumber ?: return null to null
        val seasons = fetchSeasons(seriesId).filter { (it.index ?: 0) > 0 }.sortedBy { it.index }
        val current = seasonEpisodes(seriesId, seasonNumber).sortedBy { it.episodeNumber }
        val position = current.indexOfFirst { it.contentID == watch.contentID }
        if (position < 0) return null to null
        val title = seasons.firstOrNull { it.index == seasonNumber }?.title ?: "Season $seasonNumber"
        val previous = current.getOrNull(position - 1)?.let { episode(it, seriesId, title) }
            ?: seasons.lastOrNull { (it.index ?: 0) < seasonNumber }?.let { season ->
                seasonEpisodes(seriesId, season.index!!).maxByOrNull { it.episodeNumber }?.let { episode(it, seriesId, season.title) }
            }
        val next = current.getOrNull(position + 1)?.let { episode(it, seriesId, title) }
            ?: seasons.firstOrNull { (it.index ?: 0) > seasonNumber }?.let { season ->
                seasonEpisodes(seriesId, season.index!!).minByOrNull { it.episodeNumber }?.let { episode(it, seriesId, season.title) }
            }
        return previous to next
    }

    // MARK: - Playback (protocol v3)

    private class ActivePlayback(
        val requestedFileId: String,
        val installationId: String,
        val attemptId: String,
        val stopId: String,
        var plan: SiloPlan,
        var sessionId: String,
        var requestedAudio: Int?,
        var quality: PlaybackQuality,
        var subtitleDelayMillis: Int,
        val attemptedKeys: MutableList<String>,
        var attemptCount: Int = 1,
        val sequence: AtomicLong = AtomicLong(0),
    )

    private class PendingFailure(val networkLost: Boolean, val classification: String)

    private val playbackLock = Mutex()
    private val active = ConcurrentHashMap<String, ActivePlayback>()
    private val pendingFailures = ConcurrentHashMap<String, PendingFailure>()
    @Volatile private var capabilities: SiloPlaybackCapabilities? = null

    private suspend fun playbackCapabilities(force: Boolean = false): SiloPlaybackCapabilities {
        if (!force) capabilities?.let { return it }
        val caps = get(SiloPlaybackCapabilities.serializer(), listOf("playback", "capabilities"))
        if (caps.state != "available" || !caps.allowed || 3 !in caps.protocolVersions || caps.installationId.isNullOrEmpty()) {
            throw SiloError.PlaybackTerminal("playback_unavailable", "Playback isn't available on this Silo server.", retryable = false)
        }
        capabilities = caps
        return caps
    }

    private fun clientFeatures(caps: SiloPlaybackCapabilities): List<String> =
        listOf("playback_plan_v3", "neutral_playback_v3_contract_v1", "seek_reanchor_v1", "plan_source_duration_v1")
            .filter { it in caps.features }

    override fun notePlaybackFailure(ratingKey: String, networkLost: Boolean, errorCodeName: String) {
        pendingFailures[ratingKey] = PendingFailure(networkLost, errorCodeName.lowercase().take(64))
    }

    override suspend fun playbackUrl(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String?,
        subtitleOffsetMillis: Int,
    ): String = playbackRequest(ratingKey, offsetMillis, audioStreamId, subtitleStreamId, mediaSourceId, subtitleOffsetMillis).url

    override suspend fun playbackRequest(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String?,
        subtitleOffsetMillis: Int,
    ): MediaPlaybackRequest = playbackLock.withLock {
        val failure = pendingFailures.remove(ratingKey)
        val quality = prefs.qualityBlocking()
        val current = active[ratingKey]
        val fileId = mediaSourceId ?: current?.requestedFileId ?: defaultFileId(ratingKey)
        if (current != null && current.requestedFileId == fileId) {
            val subtitleChanged = subtitleStreamId != current.plan.selectedTracks.subtitle?.index
            val operation = when {
                failure != null && !failure.networkLost -> "failure_recovery"
                audioStreamId != current.requestedAudio || subtitleChanged -> "track_change"
                quality != current.quality -> "quality_change"
                failure == null && subtitleOffsetMillis != current.subtitleDelayMillis -> {
                    current.subtitleDelayMillis = subtitleOffsetMillis
                    return@withLock request(current)
                }
                // A lost connection keeps the route eligible: a no-op track change.
                current.plan.delivery == "server_remux_progressive" -> "seek_reanchor"
                else -> "track_change"
            }
            current.subtitleDelayMillis = subtitleOffsetMillis
            val replanned = replanOrRestart(ratingKey, current, operation, offsetMillis, audioStreamId, subtitleStreamId, quality, failure)
            if (replanned != null) return@withLock request(replanned)
        } else if (current != null) {
            stop(ratingKey, current, offsetMillis, paused = true)
        }
        request(start(ratingKey, fileId, offsetMillis, audioStreamId, subtitleStreamId, quality, subtitleOffsetMillis))
    }

    override suspend fun seekPlayback(ratingKey: String, sourcePositionMillis: Int): MediaPlaybackRequest? = playbackLock.withLock {
        val current = active[ratingKey] ?: return@withLock null
        val caps = playbackCapabilities()
        if ("seek_reanchor_v1" in caps.features) {
            replanOrRestart(
                ratingKey, current, "seek_reanchor", sourcePositionMillis,
                current.requestedAudio, current.plan.selectedTracks.subtitle?.index, current.quality, null,
            )?.let { return@withLock request(it) }
        }
        stop(ratingKey, current, sourcePositionMillis, paused = false)
        request(start(
            ratingKey, current.requestedFileId, sourcePositionMillis, current.requestedAudio,
            current.plan.selectedTracks.subtitle?.index, current.quality, current.subtitleDelayMillis,
        ))
    }

    private suspend fun defaultFileId(ratingKey: String): String {
        val watch = watchDetail(ratingKey)
        return (watch.versions.firstOrNull { it.fileID == watch.userData?.lastFileID } ?: watch.versions.firstOrNull())?.fileID
            ?: throw SiloError.NoPlayableVersion
    }

    private suspend fun start(
        ratingKey: String,
        fileId: String,
        offsetMillis: Int,
        audioIndex: Int?,
        subtitleIndex: Int?,
        quality: PlaybackQuality,
        subtitleDelayMillis: Int,
        installationRetry: Boolean = true,
    ): ActivePlayback {
        val caps = playbackCapabilities()
        val profile = currentProfileId ?: throw SiloError.MissingProfile
        val body = SiloStartBody(
            installationId = caps.installationId!!,
            clientFeatures = clientFeatures(caps),
            fileId = fileId,
            profileId = profile,
            playbackAttemptId = "enve-${UUID.randomUUID()}",
            qualityPreference = qualityPreference(quality),
            startPosition = offsetMillis.coerceAtLeast(0) / 1000.0,
            audioTrackIndex = audioIndex,
            subtitleTrackIndex = subtitleIndex,
            bandwidthCapKbps = quality.maxBitrateKbps.takeIf { it > 0 },
            clientCapabilities = SiloDeviceCapabilities.clientCapabilities(maxResolution(quality)),
            clientPlaybackContext = SiloDeviceCapabilities.playbackContext(),
        )
        val decision = try {
            // Start is idempotent on the attempt id plus body, so an unanswered
            // request is retried byte-identically.
            retryingIO { send("POST", listOf("playback", "start"), SiloStartBody.serializer(), body, SiloDecision.serializer()) }
        } catch (e: SiloError.Problem) {
            if (e.id != "installation_changed" || !installationRetry) throw e
            capabilities = null
            return start(ratingKey, fileId, offsetMillis, audioIndex, subtitleIndex, quality, subtitleDelayMillis, installationRetry = false)
        }
        val plan = playablePlan(decision)
        return ActivePlayback(
            requestedFileId = fileId,
            installationId = body.installationId,
            attemptId = body.playbackAttemptId,
            stopId = UUID.randomUUID().toString(),
            plan = plan,
            sessionId = decision.sessionId ?: plan.sessionId ?: throw SiloError.DecodingError(IllegalStateException("plan without session")),
            requestedAudio = audioIndex,
            quality = quality,
            subtitleDelayMillis = subtitleDelayMillis,
            attemptedKeys = mutableListOf(plan.planAttemptKey),
        ).also { active[ratingKey] = it }
    }

    // A session that no longer exists on the server is replaced by a fresh
    // attempt at the same position (protocol §6.2); an administrator's end is not.
    private suspend fun replanOrRestart(
        ratingKey: String,
        current: ActivePlayback,
        operation: String,
        positionMillis: Int,
        audioIndex: Int?,
        subtitleIndex: Int?,
        quality: PlaybackQuality,
        failure: PendingFailure?,
    ): ActivePlayback? {
        val recovering = operation == "failure_recovery"
        if (recovering && current.attemptCount >= MAX_RECOVERY_ATTEMPTS) {
            throw SiloError.PlaybackTerminal("recovery_exhausted", "This video couldn't be played on this device.", retryable = false)
        }
        val body = SiloReplanBody(
            installationId = current.installationId,
            clientFeatures = clientFeatures(playbackCapabilities()),
            operation = operation,
            playbackAttemptId = current.attemptId,
            replanRequestId = "enve-${UUID.randomUUID()}",
            failedPlanId = current.plan.planId,
            planAttemptId = "enve-${UUID.randomUUID()}",
            planAttemptKey = current.plan.planAttemptKey,
            attemptedPlanKeys = current.attemptedKeys.takeLast(16),
            attemptCount = if (recovering) current.attemptCount + 1 else current.attemptCount,
            qualityPreference = qualityPreference(quality),
            positionSeconds = positionMillis.coerceAtLeast(0) / 1000.0,
            bandwidthCapKbps = quality.maxBitrateKbps.takeIf { it > 0 },
            selectedTracks = SiloSelectedTracks(
                audio = audioIndex?.let { SiloTrackIdentity(index = it) },
                subtitle = subtitleIndex?.let { SiloTrackIdentity(index = it) },
            ),
            failure = failure?.takeIf { recovering }?.let { SiloFailure(it.classification.ifBlank { "playback_error" }) },
            clientCapabilities = SiloDeviceCapabilities.clientCapabilities(maxResolution(quality)),
            clientPlaybackContext = SiloDeviceCapabilities.playbackContext(),
        )
        val decision = try {
            retryingIO {
                send("POST", listOf("playback", current.sessionId, "replan"), SiloReplanBody.serializer(), body, SiloDecision.serializer())
            }
        } catch (e: SiloError.Problem) {
            if (e.status == 404 || e.id == "installation_changed") {
                if (e.id == "installation_changed") capabilities = null
                active.remove(ratingKey)
                return null
            }
            throw e
        }
        val plan = try {
            playablePlan(decision)
        } catch (e: SiloError.PlaybackTerminal) {
            stop(ratingKey, current, positionMillis, paused = true)
            throw e
        }
        if (recovering) current.attemptCount += 1
        current.plan = plan
        current.sessionId = decision.sessionId ?: plan.sessionId ?: current.sessionId
        current.requestedAudio = audioIndex
        current.quality = quality
        if (plan.planAttemptKey !in current.attemptedKeys) current.attemptedKeys += plan.planAttemptKey
        return current
    }

    private fun playablePlan(decision: SiloDecision): SiloPlan {
        decision.plan?.takeIf { decision.outcome == "playable" }?.let { return it }
        val terminal = decision.terminal
        throw SiloError.PlaybackTerminal(terminal?.reason ?: decision.outcome, terminal?.message.orEmpty(), terminal?.retryable ?: false)
    }

    private suspend fun request(playback: ActivePlayback): MediaPlaybackRequest {
        val plan = playback.plan
        val timeline = plan.timeline
        val selectedSubtitle = plan.subtitle.inventory.firstOrNull { it.trackId == plan.subtitle.trackId }
        return MediaPlaybackRequest(
            url = api.resolve(plan.stream.url),
            headers = plan.stream.headers + api.mediaHeaders(),
            timelineOffsetMillis = (timeline.timelineOffsetSeconds * 1000).toLong(),
            playerStartMillis = (timeline.playerStartSeconds * 1000).toLong(),
            sourceDurationMillis = plan.source.durationSeconds?.let { (it * 1000).toLong() },
            canSeekAnywhere = timeline.canSeekAnywhere,
            serverSelectsTracks = true,
            subtitle = plan.subtitle.artifact?.let { artifact ->
                PlaybackSubtitle(
                    url = subtitleUrl(artifact, timeline, playback.subtitleDelayMillis),
                    mimeType = artifact.mimeType,
                    language = selectedSubtitle?.language,
                    label = selectedSubtitle?.label ?: selectedSubtitle?.language ?: "Subtitles",
                )
            },
            subtitleStreams = plan.subtitle.inventory.filterNot { it.unplayable }.map { track ->
                PlexVideoStream(
                    id = track.combinedIndex, isAudio = false, isDefault = track.default,
                    isSelected = track.trackId == plan.subtitle.trackId,
                    displayTitle = track.label ?: track.language ?: "Subtitle ${track.combinedIndex + 1}",
                    language = track.language, codec = track.codec,
                )
            },
            selectedSubtitleId = plan.selectedTracks.subtitle?.index,
        )
    }

    // Sidecar cues carry source time; VTT receivers may ask the server to shift
    // them onto the player clock (plus the viewer's subtitle delay).
    private fun subtitleUrl(artifact: SiloSubtitleArtifact, timeline: SiloTimeline, delayMillis: Int): String {
        val url = api.resolve(artifact.url)
        val shift = artifact.timingOriginSeconds - timeline.timelineOffsetSeconds + delayMillis / 1000.0
        if (shift == 0.0 || !artifact.format.equals("vtt", ignoreCase = true)) return url
        val parsed = url.toHttpUrlOrNull() ?: return url
        return parsed.newBuilder().addQueryParameter("timestamp_offset", shift.toString()).build().toString()
    }

    override fun playbackStatus(ratingKey: String): PlaybackStatus? {
        val plan = active[ratingKey]?.plan ?: return null
        val method = when (plan.delivery) {
            "original_http" -> "Direct Play"
            "server_remux_progressive", "server_remux_hls" -> "Direct Stream"
            else -> "Transcode"
        }
        return PlaybackStatus(method, plan.decisionReason.replace('_', ' ').ifBlank { null })
    }

    override suspend fun reportPlaybackStart(ratingKey: String, offsetMillis: Int) =
        reportPlaybackProgress(ratingKey, offsetMillis, 0, paused = false)

    override suspend fun reportPlaybackProgress(ratingKey: String, offsetMillis: Int, durationMillis: Int, paused: Boolean) {
        val playback = active[ratingKey] ?: return
        val body = SiloProgressBody(playback.installationId, playback.sequence.incrementAndGet(), offsetMillis.coerceAtLeast(0) / 1000.0, paused)
        try {
            send("POST", listOf("playback", playback.sessionId, "progress"), SiloProgressBody.serializer(), body, SiloPlaybackMutation.serializer())
        } catch (e: SiloError) {
            // An expired or ended session is replaced at the next recovery.
            if (e is SiloError.PlaybackSessionEnded || (e is SiloError.Problem && e.status == 404)) active.remove(ratingKey, playback)
            throw e
        }
    }

    override suspend fun reportPlaybackStop(ratingKey: String, offsetMillis: Int, durationMillis: Int) {
        val playback = active.remove(ratingKey) ?: return
        stop(ratingKey, playback, offsetMillis, paused = true)
    }

    // The stop body, stop_id included, is fixed before the first try so every
    // retry replays the same receipt.
    private suspend fun stop(ratingKey: String, playback: ActivePlayback, offsetMillis: Int, paused: Boolean) {
        active.remove(ratingKey, playback)
        val body = SiloStopBody(playback.installationId, playback.stopId, playback.sequence.incrementAndGet(), offsetMillis.coerceAtLeast(0) / 1000.0, paused)
        try {
            retryingIO { send("DELETE", listOf("playback", playback.sessionId), SiloStopBody.serializer(), body, SiloPlaybackMutation.serializer()) }
        } catch (e: SiloError) {
            if (e is SiloError.PlaybackSessionEnded || (e is SiloError.Problem && e.status == 404)) return
            throw e
        }
    }

    private suspend fun <T> retryingIO(block: suspend () -> T): T {
        var last: IOException? = null
        repeat(3) { attempt ->
            try {
                return block()
            } catch (e: IOException) {
                last = e
                if (attempt < 2) delay(1_000L shl attempt)
            }
        }
        throw last!!
    }

    // MARK: - Downloads

    override fun downloadInfo(ratingKey: String, partKey: String?): Pair<String, String>? = null

    // Original bytes from the authenticated direct-download route; credentials are
    // rebuilt on every attempt, never persisted with the record.
    override suspend fun downloadRequest(ratingKey: String, partKey: String?): MediaDownloadRequest {
        if (!supportsDownload) throw SiloError.DownloadNotAllowed
        val watch = watchDetail(ratingKey)
        val version = watch.versions.firstOrNull { it.fileID == partKey }
            ?: watch.versions.firstOrNull { it.fileID == watch.userData?.lastFileID }
            ?: watch.versions.firstOrNull()
            ?: throw SiloError.NoPlayableVersion
        val captured = connection
        val identity = currentOfflineProgressIdentity()
        val headers = api.mediaHeaders()
        if (connection != captured) throw SiloError.NotAuthenticated
        return MediaDownloadRequest(
            url = api.url(listOf("direct-download"), listOf("file_id" to version.fileID)).toString(),
            extension = version.container.lowercase().ifBlank { "mkv" },
            headers = headers,
            offlineProgressIdentity = identity,
        )
    }

    // MARK: - Offline progress

    // Server and account are asked live, so a re-pointed URL, another account's
    // token or a different deployment never matches a captured identity.
    private suspend fun currentOfflineProgressIdentity(): OfflineProgressIdentity {
        val origin = normalizedOrigin(connection.url) ?: throw SiloError.InvalidUrl
        val profile = currentProfileId ?: throw SiloError.MissingProfile
        val captured = connection
        val installationId = playbackCapabilities(force = true).installationId ?: throw SiloError.NotAuthenticated
        val accountId = get(SiloUser.serializer(), listOf("account", "me"), auth = SiloAuth.ACCOUNT).id
        if (connection != captured || accountId != captured.userId) throw SiloError.NotAuthenticated
        return OfflineProgressIdentity(connectionId, origin, accountId, profile, installationId)
    }

    override suspend fun replayOfflineProgress(identity: OfflineProgressIdentity, events: List<OfflinePlaybackProgress>): Set<String> {
        val stored = connectionStore.awaitLoaded().firstOrNull { it.id == connectionId } ?: return emptySet()
        // Local scope is checked before any request leaves the device.
        if (identity.connectionId != connectionId || stored.url != connection.url ||
            stored.providerData["profileId"] != currentProfileId || currentProfileId != identity.profileId ||
            normalizedOrigin(connection.url) != identity.origin
        ) return emptySet()
        if (currentOfflineProgressIdentity() != identity) return emptySet()
        val applied = mutableSetOf<String>()
        for (batch in events.filter { it.identity == identity }.chunked(MAX_PROGRESS_SYNC_ITEMS)) {
            val current = connectionStore.awaitLoaded().firstOrNull { it.id == connectionId } ?: break
            if (current.userId != identity.accountId || normalizedOrigin(current.url) != identity.origin ||
                current.providerData["profileId"] != identity.profileId || currentProfileId != identity.profileId
            ) break
            val result = try {
                syncProgress(identity.profileId, batch)
            } catch (e: SiloError) {
                break
            } catch (e: IOException) {
                break
            }
            applied += acknowledgedEvents(batch, result)
        }
        return applied
    }

    // Pinned to the captured profile: a switch mid-flight is refused, never written elsewhere.
    private suspend fun syncProgress(profileId: String, batch: List<OfflinePlaybackProgress>): SiloProgressSyncBatchResult {
        val body = SiloProgressSyncRequest(batch.map(::progressSyncItem))
        val response = api.send(
            "POST", api.url(listOf("sync", "progress")), SiloAuth.PROFILE,
            siloJson.encodeToString(SiloProgressSyncRequest.serializer(), body), mapOf("X-Profile-Id" to profileId),
        )
        return decode(SiloProgressSyncBatchResult.serializer(), response)
    }

    // MARK: - Watch state

    override suspend fun setWatched(ratingKey: String) = fire("POST", listOf("watched", ratingKey))

    override suspend fun setUnwatched(ratingKey: String) = fire("DELETE", listOf("watched", ratingKey))

    // MARK: - Admin (acting admin: account credential, no profile)

    override suspend fun refreshLibrary(libraryId: String) {
        send(
            "POST", listOf("libraries", libraryId, "refresh-metadata"), SiloLibraryRefreshBody.serializer(),
            SiloLibraryRefreshBody("quick"), JsonObject.serializer(), SiloAuth.ACCOUNT,
        )
    }

    // Starts a scan of every library; reports the first refusal after trying them all.
    override suspend fun refreshAllLibraries() {
        val failures = fetchAdminLibraries().mapNotNull { library ->
            try {
                send(
                    "POST", listOf("scan"), SiloLibraryIdBody.serializer(), SiloLibraryIdBody(library.id),
                    JsonObject.serializer(), SiloAuth.ACCOUNT,
                )
                null
            } catch (e: SiloError) {
                e
            }
        }
        failures.firstOrNull()?.let { throw it }
    }

    suspend fun fetchAdminStats(): SiloAdminStats =
        get(SiloAdminStats.serializer(), listOf("admin", "stats"), auth = SiloAuth.ACCOUNT)

    suspend fun fetchServerStatus(): SiloServerStatus =
        get(SiloServerStatus.serializer(), listOf("admin", "server", "status"), auth = SiloAuth.ACCOUNT)

    suspend fun fetchAdminLibraries(): List<SiloLibrary> =
        get(SiloLibraryCollection.serializer(), listOf("libraries"), auth = SiloAuth.ACCOUNT).items

    suspend fun fetchAdminSessions(): List<SiloPlaybackSession> {
        val sessions = mutableListOf<SiloPlaybackSession>()
        var cursor: String? = null
        do {
            val page = get(
                SiloAdminSessionCollection.serializer(), listOf("admin", "sessions"),
                listOfNotNull("limit" to "100", cursor?.let { "cursor" to it }), SiloAuth.ACCOUNT,
            )
            sessions += page.items
            cursor = page.page.nextCursor.takeIf { page.page.hasMore }
        } while (cursor != null)
        return sessions
    }

    suspend fun cancelScan(libraryId: String) {
        send(
            "POST", listOf("scan", "cancel"), SiloLibraryIdBody.serializer(), SiloLibraryIdBody(libraryId),
            JsonObject.serializer(), SiloAuth.ACCOUNT,
        )
    }

    suspend fun restartServer() = fire("POST", listOf("admin", "server", "restart"), SiloAuth.ACCOUNT, "{}")

    // MARK: - Mapping

    private fun hubItem(item: SiloCatalogItem): PlexHubItem? = when (item.type) {
        "movie" -> PlexHubItem.Movie(PlexMovie(
            id = item.contentID, ratingKey = item.contentID, title = item.title,
            year = item.year, summary = item.overview,
            contentRating = item.contentRating, studio = item.studios?.firstOrNull(),
            audienceRating = item.ratingTMDB ?: item.ratingIMDB, criticRating = item.ratingIMDB,
            durationMillis = item.durationMillis,
            viewOffsetMillis = item.positionSeconds?.let { (it * 1000).toInt() },
            viewCount = item.viewCount,
            thumbPath = item.posterURL, artPath = item.backdropURL,
            partKey = null, addedAt = epochSeconds(item.addedAt),
            genres = item.genres,
            lastViewedAt = epochSeconds(item.sortMetrics?.viewedAt),
        ))
        "series" -> PlexHubItem.Show(PlexShow(
            id = item.contentID, ratingKey = item.contentID, title = item.title,
            year = item.year, summary = item.overview,
            contentRating = item.contentRating,
            audienceRating = item.ratingTMDB ?: item.ratingIMDB, criticRating = item.ratingIMDB,
            thumbPath = item.posterURL, artPath = item.backdropURL,
            childCount = null,
            leafCount = item.userState?.let { s -> s.watchedCount?.let { w -> s.unplayedCount?.let { it + w } } },
            viewedLeafCount = item.userState?.watchedCount,
            addedAt = epochSeconds(item.addedAt),
            genres = item.genres,
            studio = item.studios?.firstOrNull(),
            lastViewedAt = epochSeconds(item.sortMetrics?.viewedAt),
        ))
        "episode" -> PlexHubItem.Episode(PlexEpisode(
            id = item.contentID, ratingKey = item.contentID, title = item.title,
            summary = item.overview,
            index = item.episodeNumber, parentIndex = item.seasonNumber,
            durationMillis = item.durationMillis,
            viewOffsetMillis = item.positionSeconds?.let { (it * 1000).toInt() },
            viewCount = item.viewCount,
            thumbPath = item.backdropURL ?: item.posterURL, artPath = item.backdropURL,
            grandparentTitle = item.seriesTitle, grandparentRatingKey = item.seriesID,
            grandparentThumbPath = item.seriesPosterURL ?: item.posterURL,
            parentTitle = item.seasonNumber?.let { "Season $it" },
            partKey = null, addedAt = epochSeconds(item.addedAt),
            lastViewedAt = epochSeconds(item.sortMetrics?.viewedAt),
        ))
        else -> null
    }

    private fun hubItem(detail: SiloItemDetail): PlexHubItem? {
        val durationMillis = detail.runtime?.let { it * 60_000 }
        val viewOffset = detail.userData?.takeUnless { it.played }?.positionSeconds?.let { (it * 1000).toInt() }
        val played = detail.userState?.played == true || detail.userData?.played == true
        return when (detail.type) {
            "movie" -> PlexHubItem.Movie(PlexMovie(
                id = detail.contentID, ratingKey = detail.contentID, title = detail.title,
                year = detail.year, summary = detail.overview,
                contentRating = detail.contentRating, studio = detail.studios.firstOrNull(),
                audienceRating = detail.ratingTMDB ?: detail.ratingIMDB, criticRating = detail.ratingIMDB,
                durationMillis = durationMillis, viewOffsetMillis = viewOffset,
                viewCount = if (played) 1 else 0,
                thumbPath = detail.posterURL, artPath = detail.backdropURL,
                partKey = detail.versions.firstOrNull()?.fileID, addedAt = epochSeconds(detail.addedAt),
                genres = detail.genres,
                directors = detail.crew.filter { it.job == "Director" }.map { it.name },
                writers = detail.crew.filter { it.job == "Writer" }.map { it.name },
            ))
            "series" -> PlexHubItem.Show(PlexShow(
                id = detail.contentID, ratingKey = detail.contentID, title = detail.title,
                year = detail.year, summary = detail.overview,
                contentRating = detail.contentRating,
                audienceRating = detail.ratingTMDB ?: detail.ratingIMDB, criticRating = detail.ratingIMDB,
                thumbPath = detail.posterURL, artPath = detail.backdropURL,
                childCount = detail.seasonCount,
                leafCount = detail.episodeCount,
                viewedLeafCount = detail.userData?.watchedCount,
                addedAt = epochSeconds(detail.addedAt),
                genres = detail.genres,
                studio = detail.studios.firstOrNull(),
            ))
            "episode" -> PlexHubItem.Episode(PlexEpisode(
                id = detail.contentID, ratingKey = detail.contentID, title = detail.title,
                summary = detail.overview,
                index = detail.episodeNumber, parentIndex = detail.seasonNumber,
                durationMillis = durationMillis, viewOffsetMillis = viewOffset,
                viewCount = if (played) 1 else 0,
                thumbPath = detail.backdropURL ?: detail.posterURL, artPath = detail.backdropURL,
                grandparentTitle = detail.seriesTitle, grandparentRatingKey = detail.seriesID,
                grandparentThumbPath = detail.seriesPosterURL ?: detail.posterURL,
                parentTitle = detail.seasonNumber?.let { "Season $it" },
                partKey = detail.versions.firstOrNull()?.fileID, addedAt = epochSeconds(detail.addedAt),
            ))
            else -> null
        }
    }

    private fun episode(ep: SiloEpisode, seriesId: String, seasonTitle: String) = PlexEpisode(
        id = ep.contentID, ratingKey = ep.contentID, title = ep.title,
        summary = ep.overview,
        index = ep.episodeNumber, parentIndex = ep.seasonNumber,
        durationMillis = ep.runtime.takeIf { it > 0 }?.let { it * 60_000 },
        viewOffsetMillis = ep.userData?.takeUnless { it.played }?.positionSeconds?.let { (it * 1000).toInt() },
        viewCount = if (ep.userData?.played == true) 1 else 0,
        thumbPath = ep.stillURL, artPath = ep.stillURL,
        grandparentTitle = null, grandparentRatingKey = seriesId,
        grandparentThumbPath = null,
        parentTitle = seasonTitle,
        partKey = null, addedAt = null,
    )

    private fun versionLabel(index: Int, version: SiloWatchVersion): String {
        val parts = buildList {
            version.editionRaw?.takeIf { it.isNotBlank() }?.let { add(it) }
            version.resolution.takeIf { it.isNotBlank() }?.let { add(it) }
            version.container.takeIf { it.isNotBlank() }?.let { add(it.uppercase()) }
            version.codecVideo.takeIf { it.isNotBlank() }?.let { add(it.uppercase()) }
            if (version.hdr) add("HDR")
        }
        return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ") ?: "Version ${index + 1}"
    }

    private fun markers(version: SiloWatchVersion?): List<PlexMarker> = buildList {
        val segments = version?.markerSegments.orEmpty()
        segments.firstOrNull { it.kind == "intro" }?.let {
            add(PlexMarker(PlexMarkerKind.INTRO, (it.startSeconds * 1000).toInt(), (it.endSeconds * 1000).toInt()))
        }
        segments.firstOrNull { it.kind == "credits" }?.let {
            add(PlexMarker(PlexMarkerKind.CREDITS, (it.startSeconds * 1000).toInt(), (it.endSeconds * 1000).toInt()))
        }
    }

    private fun epochSeconds(iso: String?): Long? =
        iso?.let { runCatching { Instant.parse(it).epochSecond }.getOrNull() }

    private val SiloCatalogItem.durationMillis: Int?
        get() = durationSeconds?.let { (it * 1000).toInt() } ?: runtime?.let { it * 60_000 }

    private val SiloCatalogItem.viewCount: Int?
        get() = if (userState?.played == true) 1 else sortMetrics?.playCount

    companion object {
        private const val MAX_RECOVERY_ATTEMPTS = 8
        private const val MAX_PROGRESS_SYNC_ITEMS = 100

        fun normalizedOrigin(url: String): String? {
            val parsed = url.trim().toHttpUrlOrNull() ?: return null
            return "${parsed.scheme}://${parsed.host}:${parsed.port}${parsed.encodedPath.trimEnd('/')}"
        }

        fun progressSyncItem(event: OfflinePlaybackProgress) = SiloProgressSyncItem(
            clientRef = event.eventId,
            mediaItemId = event.itemId,
            positionMs = event.positionMillis,
            durationMs = event.durationMillis,
            forceOverwrite = event.forceOverwrite,
            updatedAt = Instant.ofEpochMilli(event.observedAtMillis).toString(),
        )

        // Only a per-item success echoing the event's own ref, item and slot counts.
        fun acknowledgedEvents(batch: List<OfflinePlaybackProgress>, result: SiloProgressSyncBatchResult): Set<String> =
            result.items.mapNotNullTo(mutableSetOf()) { item ->
                val event = batch.getOrNull(item.index) ?: return@mapNotNullTo null
                event.eventId.takeIf {
                    item.status == "success" && item.clientRef == event.eventId && item.mediaItemId == event.itemId
                }
            }

        // Sort fields the server's catalog allowlist accepts; unplayed count has none.
        fun catalogSortField(sort: PlexLibrarySort): String? = when (sort) {
            PlexLibrarySort.TITLE -> "title"
            PlexLibrarySort.YEAR -> "year"
            PlexLibrarySort.RELEASE_DATE -> "release_date"
            PlexLibrarySort.LAST_EPISODE_AIRED -> "last_air_date"
            PlexLibrarySort.ADDED_AT -> "added_at"
            PlexLibrarySort.LAST_VIEWED -> "date_viewed"
            PlexLibrarySort.RATING -> "rating_tmdb"
            PlexLibrarySort.DURATION -> "runtime"
            PlexLibrarySort.UNPLAYED_COUNT -> null
        }

        fun qualityPreference(quality: PlaybackQuality): String = when (quality) {
            PlaybackQuality.AUTO -> "auto"
            PlaybackQuality.ORIGINAL -> "original"
            else -> quality.videoResolution.substringAfter('x') + "p"
        }

        fun maxResolution(quality: PlaybackQuality): String = when (quality) {
            PlaybackQuality.AUTO, PlaybackQuality.ORIGINAL -> "2160p"
            else -> quality.videoResolution.substringAfter('x') + "p"
        }
    }
}

private val String.siloLibraryKind: PlexLibraryKind?
    get() {
        val value = lowercase()
        return when {
            value.contains("movie") || value.contains("mixed") -> PlexLibraryKind.MOVIE
            value.contains("series") || value.contains("show") || value.contains("tv") -> PlexLibraryKind.SHOW
            else -> null
        }
    }
