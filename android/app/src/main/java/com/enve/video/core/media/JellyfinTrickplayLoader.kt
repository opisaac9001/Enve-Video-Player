package com.enve.video.core.media

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.enve.video.core.network.InsecureHttp
import com.enve.video.providers.plex.PlexTrickplayInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Request
import kotlin.math.min

class JellyfinTrickplayLoader(private val info: PlexTrickplayInfo?) {
    private val sheetCache = HashMap<Int, Bitmap>()
    private val frameCache = HashMap<Int, Bitmap>()
    private val loadingSheets = mutableSetOf<Int>()

    val isAvailable: Boolean get() =
        info != null && info.thumbnailCount > 0 && info.intervalMillis > 0 && info.tileWidth > 0 && info.tileHeight > 0

    suspend fun thumbnail(ms: Int): Bitmap? {
        val i = info ?: return null
        if (!isAvailable) return null
        val thumbnailIndex = (ms.coerceAtLeast(0) / i.intervalMillis).coerceIn(0, i.thumbnailCount - 1)
        frameCache[thumbnailIndex]?.let { return it }
        val tilesPerSheet = i.tileWidth * i.tileHeight
        if (tilesPerSheet <= 0) return null
        val sheetIndex = thumbnailIndex / tilesPerSheet
        val tileInSheet = thumbnailIndex - sheetIndex * tilesPerSheet
        val sheet = loadSheet(sheetIndex) ?: return null
        val firstThumbInSheet = sheetIndex * tilesPerSheet
        val thumbsInSheet = min(tilesPerSheet, i.thumbnailCount - firstThumbInSheet)
        val sheetColumns = if (thumbsInSheet >= i.tileWidth) i.tileWidth else thumbsInSheet
        val sheetRows = (thumbsInSheet + i.tileWidth - 1) / i.tileWidth
        if (sheetColumns <= 0 || sheetRows <= 0) return null
        val tileColumn = tileInSheet % i.tileWidth
        val tileRow = tileInSheet / i.tileWidth
        val cellWidth = sheet.width / sheetColumns
        val cellHeight = sheet.height / sheetRows
        val x = tileColumn * cellWidth
        val y = tileRow * cellHeight
        if (x < 0 || y < 0 || x + cellWidth > sheet.width || y + cellHeight > sheet.height) return null
        val frame = Bitmap.createBitmap(sheet, x, y, cellWidth, cellHeight)
        frameCache[thumbnailIndex] = frame
        return frame
    }

    private suspend fun loadSheet(sheetIndex: Int): Bitmap? {
        sheetCache[sheetIndex]?.let { return it }
        if (!loadingSheets.add(sheetIndex)) return null
        val sheet = withContext(Dispatchers.IO) {
            runCatching {
                val url = info!!.sheetUrlPattern.format(sheetIndex)
                InsecureHttp.client.newCall(Request.Builder().url(url).get().build()).execute().use { response ->
                    if (!response.isSuccessful) return@runCatching null
                    response.body?.bytes()?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
                }
            }.getOrNull()
        }
        loadingSheets.remove(sheetIndex)
        if (sheet != null) sheetCache[sheetIndex] = sheet
        return sheet
    }
}
