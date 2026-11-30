package com.enve.video.core.downloads

import android.content.Context
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.providers.MediaDownloadRequest
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.providers.plex.PlexHubItem
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

// Streams single-file downloads to app storage with live progress, resuming
// interrupted transfers from their partial file. Uses InsecureHttp so self-signed
// LAN servers work. Each transfer owns its DownloadStore record via transferId.
@Singleton
class DownloadManager @Inject constructor(
    @ApplicationContext private val context: Context,
    private val store: DownloadStore,
    private val registry: ProviderRegistry,
    private val connectionStore: ConnectionStore,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val jobs = mutableMapOf<String, Job>()

    // Serializes record ownership changes with the file operations they imply.
    private val ownership = Mutex()

    private val downloadsDir: File by lazy {
        File(context.filesDir, "downloads").apply { mkdirs() }
    }

    // No transfer survives a process restart, so PENDING/DOWNLOADING records are
    // stale: fail them as resumable, keeping partial bytes for a Range retry.
    fun reconcileStaleDownloads() {
        scope.launch { failOrphanedTransfers(INTERRUPTED) }
    }

    suspend fun handleForegroundServiceTimeout() {
        val active = synchronized(jobs) { jobs.values.toList() }
        active.forEach { it.cancel() }
        active.joinAll()
        failOrphanedTransfers("Android paused this download; tap to resume")
    }

    // Full download teardown for a removed source: cancel active jobs, delete the
    // media + sidecar files, and drop the records so nothing is orphaned on disk.
    suspend fun removeAllForConnection(connectionId: String) {
        store.current().filter { it.connectionId == connectionId }.forEach { remove(it, liveJob(it.key)) }
    }

    fun enqueue(record: DownloadRecord) {
        val seed = record.copy(partKey = record.partKey?.takeUnless { "://" in it })
        launchTransfer(seed.connectionId, seed.ratingKey, seed)
    }

    // Rebuilds the URL and auth from the provider, so it works from the Downloads tab alone.
    fun retry(connectionId: String, ratingKey: String) =
        launchTransfer(connectionId, ratingKey, seed = null)

    fun cancel(connectionId: String, ratingKey: String) {
        val record = store.record(connectionId, ratingKey) ?: return
        val job = liveJob(record.key)?.also { it.cancel() }
        scope.launch { remove(record, job) }
    }

    private fun liveJob(key: String): Job? = synchronized(jobs) { jobs[key]?.takeIf { it.isActive } }

    private fun launchTransfer(connectionId: String, ratingKey: String, seed: DownloadRecord?) {
        val key = downloadKey(connectionId, ratingKey)
        synchronized(jobs) {
            val previous = jobs[key]
            if (previous?.isActive == true) return
            val transferId = UUID.randomUUID().toString()
            val job = scope.launch(start = CoroutineStart.LAZY) {
                // A cancelled predecessor may still be unwinding its socket and files.
                previous?.join()
                transfer(connectionId, ratingKey, transferId, seed)
            }
            jobs[key] = job
            job.invokeOnCompletion { synchronized(jobs) { if (jobs[key] === job) jobs.remove(key) } }
            job.start()
        }
    }

    private suspend fun transfer(
        connectionId: String,
        ratingKey: String,
        transferId: String,
        seed: DownloadRecord?,
    ) {
        var record = ownership.withLock { store.claim(connectionId, ratingKey, transferId, seed) } ?: return
        // Started only once the PENDING record is persisted, so the service's first
        // observation can't see nothing active and stop.
        try {
            DownloadForegroundService.start(context)
        } catch (e: IllegalStateException) {
            update(record) { it.copy(status = DownloadStatus.FAILED, statusMessage = "Open Enve to download; tap to retry") }
            return
        }
        var retries = 0
        val partial = File(downloadsDir, "${record.fileStem}.part")
        while (true) {
            val failure = try {
                val source = resolveRequest(record)
                transferAttempt(
                    client = InsecureHttp.client,
                    source = source,
                    partial = partial,
                    validator = record.validator,
                    minFreeBytes = MIN_FREE_BYTES,
                    onStart = { validator, progress ->
                        update(record) {
                            it.copy(status = DownloadStatus.DOWNLOADING, progress = progress, statusMessage = null, validator = validator)
                        }?.let { record = it }
                    },
                    onProgress = { progress -> update(record) { it.copy(progress = progress) } },
                )
                commit(record, partial, source)
                return
            } catch (e: CancellationException) {
                throw e
            } catch (e: DownloadFailure) {
                e
            } catch (e: IOException) {
                DownloadFailure(INTERRUPTED, transient = true)
            } catch (e: Exception) {
                DownloadFailure("Download interrupted; tap to retry", transient = false)
            }
            // A cancelled call surfaces as an IOException; don't record it as a failure.
            currentCoroutineContext().ensureActive()
            if (!failure.transient || retries == RETRY_DELAYS_MS.size) {
                update(record) { it.copy(status = DownloadStatus.FAILED, statusMessage = failure.message) }
                return
            }
            update(record) { it.copy(status = DownloadStatus.PENDING, statusMessage = "Waiting to retry…") }
            delay(RETRY_DELAYS_MS[retries++])
        }
    }

    private suspend fun resolveRequest(record: DownloadRecord): MediaDownloadRequest {
        val provider = provider(record) ?: throw DownloadFailure("Reconnect this source to download", transient = false)
        // Records from older builds lack the part path; without it Plex would transcode instead.
        val partKey = record.partKey ?: when (val item = provider.fetchItem(record.ratingKey)) {
            is PlexHubItem.Movie -> item.movie.partKey
            is PlexHubItem.Episode -> item.episode.partKey
            else -> null
        }?.takeUnless { "://" in it }
        return provider.downloadRequest(record.ratingKey, partKey)
            ?: throw DownloadFailure("Can't reach the download source", transient = true)
    }

    private suspend fun commit(record: DownloadRecord, partial: File, source: MediaDownloadRequest) {
        val subtitles = fetchSidecars(record)
        currentCoroutineContext().ensureActive()
        withContext(NonCancellable) {
            ownership.withLock {
                val media = File(downloadsDir, "${record.fileStem}.${source.extension}")
                if (!partial.renameTo(media)) throw DownloadFailure("Couldn't save the downloaded file", transient = false)
                val completed = update(record) {
                    it.copy(
                        status = DownloadStatus.COMPLETED,
                        progress = 1f,
                        localPath = media.absolutePath,
                        subtitles = subtitles,
                        statusMessage = null,
                        validator = null,
                        offlineProgressIdentity = source.offlineProgressIdentity,
                    )
                }
                if (completed == null) {
                    media.delete()
                    subtitles.forEach { File(it.path).delete() }
                }
            }
        }
    }

    // External subtitle sidecars keep the offline copy's subtitle options.
    private suspend fun fetchSidecars(record: DownloadRecord): List<DownloadedSubtitle> {
        val provider = provider(record) ?: return emptyList()
        val sidecars = runCatching { provider.subtitleSidecars(record.ratingKey) }.getOrDefault(emptyList())
        currentCoroutineContext().ensureActive()
        return sidecars.mapIndexedNotNull { i, sc ->
            val file = File(downloadsDir, "${record.fileStem}.sub$i.${sc.ext}")
            val stored = runCatching {
                InsecureHttp.client.newCall(Request.Builder().url(sc.url).get().build()).executeCancellable { resp ->
                    val bytes = resp.body?.bytes()
                    if (!resp.isSuccessful || bytes == null || bytes.isEmpty()) false
                    else { file.writeBytes(bytes); true }
                }
            }.getOrDefault(false)
            currentCoroutineContext().ensureActive()
            if (stored) DownloadedSubtitle(file.absolutePath, sc.language, sc.displayTitle, sc.isForced) else null
        }
    }

    private suspend fun provider(record: DownloadRecord): MediaProvider? =
        connectionStore.awaitLoaded().firstOrNull { it.id == record.connectionId }?.let { registry.mediaProvider(it) }

    private suspend fun remove(record: DownloadRecord, job: Job?) {
        job?.cancelAndJoin()
        ownership.withLock {
            val current = store.current().firstOrNull { it.key == record.key } ?: return
            // A transfer enqueued after this removal was requested wins.
            if (current.transferId != record.transferId &&
                (liveJob(record.key) != null || current.status == DownloadStatus.COMPLETED || current.status == DownloadStatus.FAILED)
            ) return
            store.removeTransfer(current.connectionId, current.ratingKey, current.transferId) ?: return
            current.localPath?.let { File(it).delete() }
            current.subtitles.forEach { File(it.path).delete() }
            ownedFiles(current).forEach { it.delete() }
        }
    }

    private suspend fun failOrphanedTransfers(message: String) = ownership.withLock {
        store.current()
            .filter { (it.status == DownloadStatus.PENDING || it.status == DownloadStatus.DOWNLOADING) && liveJob(it.key) == null }
            .forEach { record ->
                update(record) { it.copy(status = DownloadStatus.FAILED, statusMessage = message) } ?: return@forEach
                ownedFiles(record).filterNot { it.name.endsWith(".part") }.forEach { it.delete() }
            }
    }

    private suspend fun update(record: DownloadRecord, transform: (DownloadRecord) -> DownloadRecord) =
        store.updateTransfer(record.connectionId, record.ratingKey, record.transferId, transform)

    private fun ownedFiles(record: DownloadRecord): List<File> =
        downloadsDir.listFiles { file -> file.name.startsWith("${record.fileStem}.") }.orEmpty().toList()

    private companion object {
        const val INTERRUPTED = "Connection interrupted; tap to resume"
        const val MIN_FREE_BYTES = 1_000_000_000L
        val RETRY_DELAYS_MS = longArrayOf(2_000, 5_000, 15_000)
    }
}

internal class DownloadFailure(message: String, val transient: Boolean) : Exception(message)

// One HTTP attempt into [partial]. Resumes with Range + If-Range only when
// [validator] identifies the bytes already on disk; otherwise starts over.
internal suspend fun transferAttempt(
    client: OkHttpClient,
    source: MediaDownloadRequest,
    partial: File,
    validator: String?,
    minFreeBytes: Long,
    onStart: suspend (validator: String?, progress: Float) -> Unit,
    onProgress: suspend (Float) -> Unit,
): Unit = withContext(Dispatchers.IO) {
    if (validator == null) partial.delete()
    val offset = if (partial.exists()) partial.length() else 0L
    val request = Request.Builder().url(source.url).apply {
        source.headers.forEach { (name, value) -> header(name, value) }
        // Byte offsets must address the stored entity; OkHttp's transparent gzip would break them.
        header("Accept-Encoding", "identity")
        if (offset > 0 && validator != null) {
            header("Range", "bytes=$offset-")
            header("If-Range", validator)
        }
    }.get().build()

    client.newCall(request).executeCancellable { response ->
        val range = contentRange(response.header("Content-Range"))
        val start = when (response.code) {
            206 -> {
                if (offset == 0L || range?.first != offset ||
                    (strongValidator(response) != null && strongValidator(response) != validator)
                ) {
                    partial.delete()
                    throw DownloadFailure(RESUME_FAILED, transient = true)
                }
                offset
            }
            200 -> 0L
            416 -> {
                if (offset > 1024 && range?.second == offset &&
                    (strongValidator(response) == null || strongValidator(response) == validator)
                ) return@executeCancellable
                partial.delete()
                throw DownloadFailure(RESUME_FAILED, transient = true)
            }
            408, 429, in 500..599 -> throw DownloadFailure("Server temporarily unavailable", transient = true)
            401, 403 -> throw DownloadFailure("Server denied the download; check access", transient = false)
            else -> throw DownloadFailure(UNAVAILABLE, transient = false)
        }
        val body = response.body ?: throw DownloadFailure(UNAVAILABLE, transient = true)
        val total = if (start > 0) range?.second ?: -1L else body.contentLength()
        val ensureSpace = { remaining: Long ->
            if (partial.absoluteFile.parentFile!!.usableSpace - remaining.coerceAtLeast(0) < minFreeBytes) {
                throw DownloadFailure("Not enough free storage", transient = false)
            }
        }
        ensureSpace(total - start)
        onStart(if (start > 0) validator else strongValidator(response), fraction(start, total))

        var written = start
        FileOutputStream(partial, start > 0).use { output ->
            body.byteStream().use { input ->
                val buffer = ByteArray(64 * 1024)
                var reported = fraction(written, total)
                var spaceCheckedAt = written
                while (true) {
                    currentCoroutineContext().ensureActive()
                    val read = input.read(buffer)
                    if (read < 0) break
                    try {
                        output.write(buffer, 0, read)
                    } catch (e: IOException) {
                        ensureSpace(0)
                        throw DownloadFailure("Couldn't save the downloaded file", transient = false)
                    }
                    written += read
                    if (written - spaceCheckedAt >= SPACE_CHECK_BYTES) {
                        spaceCheckedAt = written
                        ensureSpace(total - written)
                    }
                    val progress = fraction(written, total)
                    if (progress - reported >= 0.01f) {
                        reported = progress
                        onProgress(progress)
                    }
                }
            }
        }
        // A short known length is a dropped stream: keep the bytes for a Range resume.
        if (total > 0 && written < total) throw DownloadFailure(INCOMPLETE, transient = true)
        if (total > 0 && written > total) {
            partial.delete()
            throw DownloadFailure(INCOMPLETE, transient = true)
        }
        // Unknown length falls back to the tiny-error-page sanity check.
        if (written <= 1024) {
            partial.delete()
            throw DownloadFailure(UNAVAILABLE, transient = false)
        }
    }
}

// OkHttp's blocking IO ignores coroutine cancellation; cancelling the call closes
// the socket so a stalled connect or read fails immediately.
internal suspend fun <T> Call.executeCancellable(block: suspend (Response) -> T): T = coroutineScope {
    val call = this@executeCancellable
    val finished = AtomicBoolean(false)
    val abortWatcher = launch(start = CoroutineStart.UNDISPATCHED) {
        try {
            awaitCancellation()
        } finally {
            // Only on abort: cancelling a finished call could close a pooled connection now in use elsewhere.
            if (!finished.get()) call.cancel()
        }
    }
    try {
        call.execute().use { block(it) }
    } finally {
        finished.set(true)
        abortWatcher.cancel()
    }
}

private const val RESUME_FAILED = "Couldn't resume; tap to retry"
private const val INCOMPLETE = "Server sent an incomplete file"
private const val UNAVAILABLE = "Server couldn't provide this download"
private const val SPACE_CHECK_BYTES = 8L * 1024 * 1024
private val contentRangePattern = Regex("""bytes\s+(?:(\d+)-\d+|\*)/(\d+|\*)""")

// (first byte, complete length) from "bytes 100-199/500" or "bytes */500"; -1 when absent.
private fun contentRange(header: String?): Pair<Long, Long>? {
    val match = header?.let { contentRangePattern.matchEntire(it.trim()) } ?: return null
    return (match.groupValues[1].toLongOrNull() ?: -1L) to (match.groupValues[2].toLongOrNull() ?: -1L)
}

// Weak ETags can't validate byte ranges (RFC 9110 §13.1.5).
private fun strongValidator(response: Response): String? =
    response.header("ETag")?.takeUnless { it.startsWith("W/") } ?: response.header("Last-Modified")

private fun fraction(written: Long, total: Long): Float =
    if (total > 0) (written.toFloat() / total).coerceIn(0f, 1f) else 0f

private fun downloadKey(connectionId: String, ratingKey: String): String = "$connectionId:$ratingKey"

// In-memory job map identity.
private val DownloadRecord.key: String get() = downloadKey(connectionId, ratingKey)

// Filesystem-safe basename that includes the connection so two servers sharing a
// ratingKey don't overwrite each other's files.
private val DownloadRecord.fileStem: String
    get() = "${connectionId.replace(Regex("[^A-Za-z0-9]"), "")}_${java.net.URLEncoder.encode(ratingKey, "UTF-8")}"
