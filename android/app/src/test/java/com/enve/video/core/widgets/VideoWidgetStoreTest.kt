package com.enve.video.core.widgets

import android.content.Context
import android.content.SharedPreferences
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import org.junit.Assert.*
import org.junit.Test

class VideoWidgetStoreTest {
    private val context = mockk<Context>()
    private val prefs = mockk<SharedPreferences>()
    private val editor = mockk<SharedPreferences.Editor>(relaxed = true)

    init {
        every { context.getSharedPreferences(any(), any()) } returns prefs
        every { prefs.edit() } returns editor
        every { prefs.getString(any(), any()) } returns null
        every { editor.clear() } returns editor
        every { editor.putInt(any(), any()) } returns editor
    }

    @Test
    fun `signed artwork URLs are replaced by fingerprints and legacy entries cleared`() {
        val url = "https://example.invalid/poster?api_key=fixture-secret"
        val item = VideoWidgetItem("source", "movie", "Movie", "Resume", 0.5f, url)
        assertEquals(setOf(0), VideoWidgetStore.save(context, listOf(item)))
        verify { editor.clear() }
        verify { editor.putString("artwork_fingerprint_0", videoArtworkFingerprint(url)) }
        verify(exactly = 0) { editor.putString(any(), url) }
        verify(exactly = 0) { editor.putString("artwork_url_0", any()) }
    }

    @Test
    fun `late artwork cannot overwrite a newly published item`() {
        every { prefs.getString("artwork_fingerprint_0", null) } returns "new-item"
        assertFalse(VideoWidgetStore.saveArtwork(context, 0, "old-item", "/fixture/old.jpg"))
        verify(exactly = 0) { prefs.edit() }
    }

    @Test
    fun `matching artwork is saved`() {
        every { prefs.getString("artwork_fingerprint_0", null) } returns "current-item"
        every { editor.putString(any(), any()) } returns editor
        assertTrue(VideoWidgetStore.saveArtwork(context, 0, "current-item", "/fixture/current.jpg"))
        verify { editor.putString("artwork_0", "/fixture/current.jpg") }
    }
}
