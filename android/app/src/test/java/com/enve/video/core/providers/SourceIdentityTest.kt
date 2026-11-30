package com.enve.video.core.providers

import com.enve.video.core.connections.mediaSources
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexMovie
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class SourceIdentityTest {
    private fun movie(title: String): PlexHubItem = PlexHubItem.Movie(PlexMovie(
        id = "42", ratingKey = "42", title = title, year = 2026, summary = null,
        contentRating = null, studio = null, audienceRating = null, criticRating = null,
        durationMillis = null, viewOffsetMillis = null, viewCount = null, thumbPath = null,
        artPath = null, partKey = null, addedAt = null,
    ))

    @Test fun identicalServerKeysKeepSeparateOwnersAndProviderKeys() {
        val first = movie("First").withSourceIdentity("server-a")
        val second = movie("Second").withSourceIdentity("server-b")
        assertNotEquals(first.id, second.id)
        assertEquals("42", first.ratingKey)
        assertEquals("42", second.ratingKey)
        assertEquals(2, dedupeHubItems(listOf(first, second)).size)
    }

    @Test fun sameTitleKeepsBothCopiesWithoutRepeatingTheSameServer() {
        val first = movie("Movie").withSourceIdentity("server-a")
        val second = movie("Movie").withSourceIdentity("server-b")
        val entries = listOf(
            HubItemSource(first, "server-a", "A"),
            HubItemSource(first, "server-a", "A"),
            HubItemSource(second, "server-b", "B"),
        )
        val grouped = hubItemSources(entries)
        assertEquals(1, dedupeHubItems(entries.map { it.item }).size)
        assertEquals(listOf("server-a", "server-b"), grouped[first.id]!!.map { it.connectionId })
        assertEquals(grouped[first.id], grouped[second.id])
    }

    @Test fun onlyAuthenticatedConnectionsEnterMergedScreensIncludingLocalFiles() {
        val local = ServerConnection("local", "Local", "content://fixture", ConnectionType.LOCAL)
        val pending = ServerConnection("pending", "Pending", "http://fixture", ConnectionType.JELLYFIN, isConnected = false)
        assertEquals(listOf(local), listOf(local, pending).mediaSources)
    }
}
