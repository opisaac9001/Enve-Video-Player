package com.enve.video.ui.marquee

import android.content.Context
import android.util.LruCache
import androidx.compose.ui.graphics.Color
import androidx.core.graphics.drawable.toBitmap
import coil.imageLoader
import coil.request.ImageRequest
import coil.request.SuccessResult

object AmbientColorStore {
    private val cache = LruCache<String, Color>(256)

    fun color(id: String, fallback: Color): Color = cache.get(id) ?: fallback

    suspend fun resolve(context: Context, id: String, artworkUrl: String?, fallback: Color): Color {
        cache.get(id)?.let { return it }
        if (artworkUrl == null) return fallback
        val result = context.imageLoader.execute(
            ImageRequest.Builder(context)
                .data(artworkUrl)
                .allowHardware(false)
                .size(64)
                .build(),
        ) as? SuccessResult ?: return fallback
        val bitmap = result.drawable.toBitmap(8, 8)
        val extracted = dominantColor(bitmap)
        val color = warmed(extracted)
        cache.put(id, color)
        return color
    }

    private fun dominantColor(bitmap: android.graphics.Bitmap): Int {
        var bestScore = -1.0
        var best = 0
        var avgR = 0.0
        var avgG = 0.0
        var avgB = 0.0
        val count = bitmap.width * bitmap.height
        for (y in 0 until bitmap.height) {
            for (x in 0 until bitmap.width) {
                val pixel = bitmap.getPixel(x, y)
                val r = android.graphics.Color.red(pixel) / 255.0
                val g = android.graphics.Color.green(pixel) / 255.0
                val b = android.graphics.Color.blue(pixel) / 255.0
                avgR += r; avgG += g; avgB += b
                val mx = maxOf(r, g, b)
                val mn = minOf(r, g, b)
                val saturation = if (mx == 0.0) 0.0 else (mx - mn) / mx
                // Favor saturated mid-brightness pixels to avoid sampling black bars.
                val score = saturation * (1 - kotlin.math.abs(mx - 0.55))
                if (score > bestScore) {
                    bestScore = score
                    best = pixel
                }
            }
        }
        if (bestScore < 0.08) {
            return android.graphics.Color.rgb(
                (avgR / count * 255).toInt(),
                (avgG / count * 255).toInt(),
                (avgB / count * 255).toInt(),
            )
        }
        return best
    }

    // Lift very dark tints so the glow reads on ink; cap glare on paper.
    private fun warmed(rgb: Int): Color {
        val hsv = FloatArray(3)
        android.graphics.Color.colorToHSV(rgb, hsv)
        hsv[1] = hsv[1].coerceIn(0.25f, 0.85f)
        hsv[2] = hsv[2].coerceIn(0.45f, 0.9f)
        return Color(android.graphics.Color.HSVToColor(hsv))
    }
}
