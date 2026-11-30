package com.enve.video.ui.marquee

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

// Progress drawn as a thin strip of film. Optional tick marks at chapter or
// intro/credits boundaries. Overlays poster bottoms, episode rows, card footers.
@Composable
fun Filmstrip(
    progress: Float,
    tint: Color,
    modifier: Modifier = Modifier,
    ticks: List<Float> = emptyList(),
    height: Dp = 3.dp,
) {
    val m = MarqueeTheme.palette
    val track = if (m.isInk) Color.White.copy(alpha = 0.14f) else Color.Black.copy(alpha = 0.10f)
    val bg = m.bg
    Canvas(
        modifier
            .height(height)
            .clip(RoundedCornerShape(50)),
    ) {
        val radius = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = radius)
        val clamped = progress.coerceIn(0f, 1f)
        drawRoundRect(
            tint,
            size = Size(maxOf(size.height, size.width * clamped), size.height),
            cornerRadius = radius,
        )
        val tickWidth = 1.5.dp.toPx()
        ticks.filter { it > 0.005f && it < 0.995f }.forEach { tick ->
            drawRect(
                bg.copy(alpha = 0.85f),
                topLeft = Offset(size.width * tick, 0f),
                size = Size(tickWidth, size.height),
            )
        }
    }
}
