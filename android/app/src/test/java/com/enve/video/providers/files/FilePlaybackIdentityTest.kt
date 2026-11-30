package com.enve.video.providers.files

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.enve.video.core.providers.FileNode
import java.io.File
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class FilePlaybackIdentityTest {
    @get:Rule val tmp = TemporaryFolder()
    private val jobs = mutableListOf<Job>()

    @After
    fun tearDown() = runBlocking { jobs.forEach { it.cancelAndJoin() } }

    private fun preferences(file: File = tmp.root.resolve("progress.preferences_pb")): DataStore<Preferences> {
        val job = SupervisorJob().also(jobs::add)
        return PreferenceDataStoreFactory.create(scope = CoroutineScope(job + Dispatchers.IO), produceFile = { file })
    }

    private fun node(url: String, stableId: String? = "file-1") =
        FileNode(id = url, name = "Movie.mp4", isFolder = false, ref = url, stableProviderId = stableId)

    private fun legacyKey(connection: String, node: FileNode) =
        UUID.nameUUIDFromBytes("$connection:${node.id}".toByteArray()).toString()

    @Test
    fun firstObservationKeepsLegacyKeyAndExistingProgress() = runBlocking {
        val store = FilePlaybackStore(preferences())
        val file = node("https://cdn.example/video?signature=original")
        val legacy = legacyKey("connection", file)
        store.update("connection", legacy, 45_000, 120_000)
        val before = store.snapshot("connection")

        assertEquals(listOf(legacy), store.ratingKeys("connection", listOf(file)))
        assertEquals(before, store.snapshot("connection"))
    }

    @Test
    fun rotatedLinksKeepCanonicalKeysAndBatchOrder() = runBlocking {
        val store = FilePlaybackStore(preferences())
        val first = node("https://cdn.example/first?signature=old")
        val second = node("https://cdn.example/second?signature=old", "file-2")
        val original = store.ratingKeys("connection", listOf(first, second))
        val rotated = listOf(second.copy(id = "new-second", ref = "new-second"), first.copy(id = "new-first", ref = "new-first"))

        assertEquals(original.reversed(), store.ratingKeys("connection", rotated))
        assertEquals(original, store.ratingKeys("connection", listOf(first, second)))
    }

    @Test
    fun mappingSurvivesStoreRestartWithoutPersistingSignedUrls() = runBlocking {
        val dataStore = preferences()
        val store = FilePlaybackStore(dataStore)
        val old = node("https://cdn.example/video?signature=private-value")
        val canonical = store.ratingKeys("connection", listOf(old))
        assertFalse(dataStore.data.first().asMap().values.any { it.toString().contains("private-value") })
        jobs.last().cancelAndJoin()

        val reopened = FilePlaybackStore(preferences())
        assertEquals(canonical, reopened.ratingKeys("connection", listOf(old.copy(id = "rotated", ref = "rotated"))))
    }

    @Test
    fun identitiesAreScopedByConnection() = runBlocking {
        val store = FilePlaybackStore(preferences())
        val file = node("https://cdn.example/video")
        val first = store.ratingKeys("first", listOf(file))
        val second = store.ratingKeys("second", listOf(file))

        assertNotEquals(first, second)
        assertEquals(first, store.ratingKeys("first", listOf(file.copy(id = "rotated"))))
        assertEquals(second, store.ratingKeys("second", listOf(file.copy(id = "rotated"))))
    }

    @Test
    fun missingStableIdKeepsExistingBehaviorWithoutWritingMappings() = runBlocking {
        val dataStore = preferences()
        val store = FilePlaybackStore(dataStore)
        val files = listOf(node("first", null), node("second", ""))

        assertEquals(files.map { legacyKey("connection", it) }, store.ratingKeys("connection", files))
        assertTrue(dataStore.data.first().asMap().isEmpty())
    }

    @Test
    fun removingConnectionOnlyRemovesItsOwnAliasesAndProgress() = runBlocking {
        val store = FilePlaybackStore(preferences())
        val file = node("old")
        store.ratingKeys("first", listOf(file))
        val retained = store.ratingKeys("second", listOf(file))
        store.removeConnection("first")
        val rotated = file.copy(id = "new")

        assertEquals(listOf(legacyKey("first", rotated)), store.ratingKeys("first", listOf(rotated)))
        assertEquals(retained, store.ratingKeys("second", listOf(rotated)))
    }

    @Test
    fun corruptMappingsFailWithoutReplacingStoredData() = runBlocking {
        val dataStore = preferences()
        val key = stringPreferencesKey("identities_connection")
        dataStore.edit { it[key] = "{invalid" }

        val result = runCatching { FilePlaybackStore(dataStore).ratingKeys("connection", listOf(node("video"))) }

        assertTrue(result.isFailure)
        assertEquals("{invalid", dataStore.data.first()[key])
    }
}
