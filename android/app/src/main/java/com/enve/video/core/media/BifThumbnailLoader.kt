package com.enve.video.core.media

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.enve.video.core.network.InsecureHttp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Request

class BifThumbnailLoader(private val url: String?) {
    private data class Frame(val ms: Int, val start: Int, val end: Int)

    private var data: ByteArray? = null
    private var frames: List<Frame> = emptyList()
    private val cache = HashMap<Int, Bitmap>()
    @Volatile private var loaded = false
    @Volatile private var loading = false

    val isAvailable: Boolean get() = url != null

    suspend fun loadIfNeeded() {
        val u = url ?: return
        if (loaded || loading) return
        loading = true
        withContext(Dispatchers.IO) {
            runCatching {
                InsecureHttp.client.newCall(Request.Builder().url(u).get().build()).execute().use { resp ->
                    if (resp.isSuccessful) resp.body?.bytes()?.let { parse(it) }
                }
            }
        }
        loading = false
        loaded = true
    }

    // Nearest thumbnail at or before [ms], decoded lazily and cached.
    fun thumbnail(ms: Int): Bitmap? {
        val d = data ?: return null
        if (frames.isEmpty()) return null
        var lo = 0
        var hi = frames.size - 1
        var found = 0
        while (lo <= hi) {
            val mid = (lo + hi) / 2
            if (frames[mid].ms <= ms) { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        cache[found]?.let { return it }
        val f = frames[found]
        if (f.start >= f.end || f.end > d.size) return null
        val img = BitmapFactory.decodeByteArray(d, f.start, f.end - f.start) ?: return null
        cache[found] = img
        return img
    }

    private fun parse(d: ByteArray) {
        val magic = byteArrayOf(0x89.toByte(), 0x42, 0x49, 0x46, 0x0d, 0x0a, 0x1a, 0x0a)
        if (d.size <= 64 || !magic.indices.all { d[it] == magic[it] }) return
        fun u32(off: Int): Int =
            (d[off].toInt() and 0xFF) or
                ((d[off + 1].toInt() and 0xFF) shl 8) or
                ((d[off + 2].toInt() and 0xFF) shl 16) or
                ((d[off + 3].toInt() and 0xFF) shl 24)

        val count = u32(12)
        val multiplier = u32(16)
        val mult = if (multiplier == 0) 1000 else multiplier
        // count+1 index entries (timestamp, offset); the last is a sentinel.
        val raw = ArrayList<Pair<Int, Int>>()
        var p = 64
        for (i in 0..count) {
            if (p + 8 > d.size) break
            raw.add(u32(p) to u32(p + 4))
            p += 8
        }
        if (raw.size < 2) return
        val result = ArrayList<Frame>()
        for (i in 0 until raw.size - 1) {
            val start = raw[i].second
            val end = raw[i + 1].second
            if (start < end && end <= d.size) result.add(Frame(raw[i].first * mult, start, end))
        }
        frames = result
        data = d
    }
}
