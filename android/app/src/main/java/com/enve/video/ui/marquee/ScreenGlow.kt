package com.enve.video.ui.marquee

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color

// Honor disabled system animations by keeping the glow static.
@Composable
fun ScreenGlow(
    tint: Color,
    breathe: Boolean,
    modifier: Modifier = Modifier,
    intensity: Float = 1f,
) {
    val lowMotion = LocalLowMotion.current
    val phase: Float
    if (breathe && !lowMotion) {
        val transition = rememberInfiniteTransition(label = "screenGlow")
        phase = transition.animateFloat(
            initialValue = 0f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(tween(5200), RepeatMode.Reverse),
            label = "breathe",
        ).value
    } else {
        phase = 0f
    }

    Canvas(modifier) {
        val base = maxOf(size.width, size.height)
        if (base <= 0f) return@Canvas
        val scale = 1f + 0.05f * phase
        drawRect(
            brush = Brush.radialGradient(
                colors = listOf(tint.copy(alpha = 0.38f * intensity), Color.Transparent),
                center = center,
                radius = base * (0.55f + 0.07f * phase) * scale,
            ),
        )
        // A solid inner stop emulates the radial gradient's start radius.
        drawRect(
            brush = Brush.radialGradient(
                0.11f to tint.copy(alpha = 0.18f * intensity),
                1f to Color.Transparent,
                center = center,
                radius = base * (0.85f + 0.10f * phase) * scale,
            ),
        )
    }
}
