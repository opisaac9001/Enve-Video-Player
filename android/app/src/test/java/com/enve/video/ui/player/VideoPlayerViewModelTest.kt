package com.enve.video.ui.player

import android.net.Uri
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadRecord
import com.enve.video.core.downloads.DownloadStatus
import com.enve.video.core.downloads.DownloadStore
import com.enve.video.core.downloads.OfflineProgressIdentity
import com.enve.video.core.downloads.OfflineProgressSync
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.playback.PlaybackEvents
import com.enve.video.core.providers.MediaPlaybackRequest
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.PreferencesManager
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkAll
import io.mockk.verify
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class VideoPlayerViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val connections = mockk<ConnectionStore>()
    private val registry = mockk<ProviderRegistry>()
    private val downloads = mockk<DownloadStore>(relaxed = true)
    private val offlineProgress = mockk<OfflineProgressSync>(relaxed = true)
    private val prefs = mockk<PreferencesManager>(relaxed = true)
    private val provider = mockk<MediaProvider>(relaxed = true)
    private val source = ServerConnection("server", "Server", "http://localhost", ConnectionType.JELLYFIN)
    private val offlineIdentity = OfflineProgressIdentity("server", "http://localhost:80", "account", "profile", "install")

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
        coEvery { connections.awaitLoaded() } returns listOf(source)
        coEvery { downloads.current() } returns emptyList()
        every { registry.mediaProvider(source) } returns provider
        every { prefs.qualityBlocking() } returns PlaybackQuality.AUTO
        coEvery { provider.fetchFullMetadata(any(), any()) } returns null
        coEvery { provider.playbackRequest(any(), any(), any(), any(), any(), any()) } returns
            MediaPlaybackRequest("http://localhost/video.mp4")
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
        unmockkAll()
    }

    @Test
    fun failedStreamRequestShowsErrorAndCanRetry() = runTest(dispatcher) {
        val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
        coEvery { provider.playbackRequest(any(), any(), any(), any(), any(), any()) } throws IOException("Disconnected")
        vm.present(source.id, "movie", "Movie")
        assertNotNull(vm.state.value.errorText)
        assertNull(vm.state.value.session)

        coEvery { provider.playbackRequest(any(), any(), any(), any(), any(), any()) } returns
            MediaPlaybackRequest("http://localhost/video.mp4")
        vm.retryPlayback()
        runCurrent()
        assertNull(vm.state.value.errorText)
        assertNotNull(vm.state.value.session)
        vm.endSession()
    }

    @Test
    fun recoveryReloadsIdenticalUrlAtLivePositionAndStopsAfterThreeAttempts() = runTest(dispatcher) {
        val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
        vm.present(source.id, "movie", "Movie")
        repeat(3) { attempt ->
            vm.recoverPlayback(42_000)
            runCurrent()
            assertEquals(attempt + 1, vm.state.value.session!!.reloadToken)
            assertEquals(42_000L, vm.state.value.session!!.startPositionMillis)
        }
        vm.recoverPlayback(42_000)
        assertNotNull(vm.state.value.errorText)
        coVerify(exactly = 4) { provider.playbackRequest(any(), any(), any(), any(), any(), any()) }
        vm.endSession()
    }

    @Test
    fun errorDuringTrackChangeStillForcesReloadOfIdenticalUrl() = runTest(dispatcher) {
        val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
        vm.present(source.id, "movie", "Movie")
        val pending = CompletableDeferred<Unit>()
        coEvery { provider.playbackRequest(any(), any(), any(), any(), any(), any()) } coAnswers {
            pending.await()
            MediaPlaybackRequest("http://localhost/video.mp4")
        }
        vm.selectAudio(1)
        runCurrent()
        vm.recoverPlayback(42_000)
        pending.complete(Unit)
        runCurrent()
        assertEquals(1, vm.state.value.session!!.reloadToken)
        assertNull(vm.state.value.errorText)
        vm.endSession()
    }

    @Test
    fun trackChangeCannotDiscardPendingRecoveryOrQuality() = runTest(dispatcher) {
        val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
        every { provider.supportsQualitySelection } returns true
        vm.present(source.id, "movie", "Movie")
        val pending = CompletableDeferred<Unit>()
        var waitForFirstRequest = true
        coEvery { provider.playbackRequest(any(), any(), any(), any(), any(), any()) } coAnswers {
            if (waitForFirstRequest) {
                waitForFirstRequest = false
                pending.await()
            }
            MediaPlaybackRequest("http://localhost/video.mp4")
        }
        vm.selectQuality(PlaybackQuality.MED_4)
        runCurrent()
        vm.recoverPlayback(42_000)
        vm.selectAudio(1)
        runCurrent()
        assertEquals(1, vm.state.value.session!!.reloadToken)
        assertEquals(PlaybackQuality.MED_4, vm.state.value.session!!.selectedQuality)
        vm.endSession()
    }

    @Test
    fun lateStreamResponseCannotReplaceANewerSession() = runTest(dispatcher) {
        val waiting = CompletableDeferred<Unit>()
        coEvery { provider.playbackRequest("first", any(), any(), any(), any(), any()) } coAnswers {
            waiting.await()
            MediaPlaybackRequest("http://localhost/first.mp4")
        }
        val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
        val first = launch { vm.present(source.id, "first", "First") }
        runCurrent()
        vm.present(source.id, "second", "Second")
        waiting.complete(Unit)
        first.join()
        assertEquals("second", vm.state.value.session!!.ratingKey)
        vm.endSession()
    }

    @Test
    fun offlineSessionNeverReportsToPreviousServerAndSavesResumeOnce() = runTest(dispatcher) {
        val file = File.createTempFile("enve-offline", ".mp4")
        try {
            mockkStatic(Uri::class)
            val uri = mockk<Uri>()
            every { Uri.fromFile(file) } returns uri
            every { uri.toString() } returns "file://${file.absolutePath}"
            val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
            vm.present(source.id, "online", "Online")
            coEvery { downloads.current() } returns listOf(DownloadRecord(
                ratingKey = "offline", connectionId = source.id, title = "Offline",
                localPath = file.absolutePath, status = DownloadStatus.COMPLETED,
            ))
            vm.present(source.id, "offline", "Offline")
            vm.updatePosition(45_000, 180_000)
            vm.endSession()
            vm.endSession()
            runCurrent()
            coVerify(exactly = 0) { provider.reportPlaybackStop("offline", any(), any()) }
            coVerify(exactly = 1) { downloads.updateResumePosition(source.id, "offline", 45_000) }
            verify(exactly = 0) { offlineProgress.record(any(), any(), any(), any(), any(), any()) }
        } finally {
            file.delete()
        }
    }

    private fun boundOfflineSession(resumeMillis: Int, block: suspend TestScope.(VideoPlayerViewModel) -> Unit) = runTest(dispatcher) {
        val file = File.createTempFile("enve-offline", ".mp4")
        try {
            mockkStatic(Uri::class)
            val uri = mockk<Uri>()
            every { Uri.fromFile(file) } returns uri
            every { uri.toString() } returns "file://${file.absolutePath}"
            coEvery { downloads.current() } returns listOf(DownloadRecord(
                ratingKey = "offline", connectionId = source.id, title = "Offline",
                localPath = file.absolutePath, status = DownloadStatus.COMPLETED,
                resumeMillis = resumeMillis, offlineProgressIdentity = offlineIdentity,
            ))
            val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
            try {
                vm.present(source.id, "offline", "Offline")
                block(vm)
                runCurrent()
            } finally {
                vm.endSession()
                runCurrent()
            }
        } finally {
            file.delete()
        }
    }

    @Test
    fun completedOfflinePlaybackQueuesFullDurationWhileLocalResumeResets() = boundOfflineSession(0) { vm ->
        vm.updatePosition(178_500, 180_000)
        vm.endSession(completed = true)
        runCurrent()
        verify(exactly = 1) { offlineProgress.record(offlineIdentity, "offline", 180_000, 180_000, false, true) }
        runCurrent()
        coVerify(exactly = 0) { downloads.updateResumePosition(source.id, "offline", any()) }
    }

    @Test
    fun backwardSeekBeforePauseQueuesForcedOverwrite() = boundOfflineSession(100_000) { vm ->
        vm.updatePosition(20_000, 180_000)
        vm.setPlaying(false)
        verify(exactly = 1) { offlineProgress.record(offlineIdentity, "offline", 20_000, 180_000, true, true) }
    }

    @Test
    fun offlineTicksCheckpointWithoutFlushingAndSkipUnmovedPositions() = boundOfflineSession(0) { vm ->
        vm.updatePosition(30_000, 180_000)
        advanceTimeBy(10_001)
        advanceTimeBy(10_001)
        verify(exactly = 1) { offlineProgress.record(offlineIdentity, "offline", 30_000, 180_000, false, false) }
        vm.endSession()
        verify(exactly = 1) { offlineProgress.record(offlineIdentity, "offline", 30_000, 180_000, false, true) }
    }

    @Test
    fun brokenLocalPathFallsBackToServer() = runTest(dispatcher) {
        coEvery { downloads.current() } returns listOf(DownloadRecord(
            ratingKey = "movie", connectionId = source.id, title = "Movie",
            localPath = "/does-not-exist/enve.mp4", status = DownloadStatus.COMPLETED,
        ))
        val vm = VideoPlayerViewModel(connections, registry, PlaybackEvents(), downloads, offlineProgress, prefs, backgroundScope)
        vm.present(source.id, "movie", "Movie")
        assertEquals("http://localhost/video.mp4", vm.state.value.session!!.streamUrl)
        vm.endSession()
    }
}
