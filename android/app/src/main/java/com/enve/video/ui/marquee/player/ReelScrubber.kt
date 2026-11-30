package com.enve.video.ui.marquee.player

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.ui.marquee.LocalLowMotion
import com.enve.video.ui.marquee.MarqueeFormat
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType

// Seek only on release; white track and time labels remain legible over dimmed video.
@Composable
fun ReelScrubber(
    fraction: Float,
    durationMs: Long,
    scrubbing: Boolean,
    onScrubStart: () -> Unit,
    onScrub: (Float) -> Unit,
    onScrubEnd: (Float) -> Unit,
    modifier: Modifier = Modifier,
    ticks: List<Float> = emptyList(),
) {
    val ember = MarqueeTheme.palette.ember
    val displaySeconds = (fraction.coerceIn(0f, 1f) * durationMs / 1000f).toLong()
    val remainingSeconds = ((1f - fraction.coerceIn(0f, 1f)) * durationMs / 1000f).toLong()
    val timeStyle = MarqueeType.ui(12.sp, FontWeight.SemiBold).copy(fontFamily = FontFamily.Monospace)

    Row(
        modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(MarqueeFormat.clock(displaySeconds), color = Color.White.copy(alpha = 0.85f), style = timeStyle)
        Bar(
            fraction = fraction,
            durationMs = durationMs,
            scrubbing = scrubbing,
            fill = ember,
            ticks = ticks,
            onScrubStart = onScrubStart,
            onScrub = onScrub,
            onScrubEnd = onScrubEnd,
            modifier = Modifier.weight(1f),
        )
        Text("-" + MarqueeFormat.clock(remainingSeconds), color = Color.White.copy(alpha = 0.55f), style = timeStyle)
    }
}

@Composable
private fun Bar(
    fraction: Float,
    durationMs: Long,
    scrubbing: Boolean,
    fill: Color,
    ticks: List<Float>,
    onScrubStart: () -> Unit,
    onScrub: (Float) -> Unit,
    onScrubEnd: (Float) -> Unit,
    modifier: Modifier = Modifier,
) {
    var localFraction by remember { mutableStateOf(fraction) }
    if (!scrubbing) localFraction = fraction
    val thickness by animateDpAsState(
        if (scrubbing) 10.dp else 5.dp,
        if (LocalLowMotion.current) snap() else tween(150),
        label = "scrubThickness",
    )
    val visibleTicks = remember(ticks) { ticks.filter { it > 0.005f && it < 0.995f } }
    val clamped = localFraction.coerceIn(0f, 1f)
    val positionLabel = MarqueeFormat.clock((clamped * durationMs / 1000f).toLong())
    val totalLabel = MarqueeFormat.clock((durationMs / 1000f).toLong())

    Box(
        modifier
            .height(30.dp)
            .semantics {
                contentDescription = "Seek bar, $positionLabel of $totalLabel"
                progressBarRangeInfo = ProgressBarRangeInfo(clamped, 0f..1f)
            }
            .pointerInput(Unit) {
                detectTapGestures(
                    onPress = {
                        onScrubStart()
                        val f = (it.x / size.width).coerceIn(0f, 1f)
                        localFraction = f; onScrub(f)
                        tryAwaitRelease()
                        onScrubEnd(localFraction)
                    },
                )
            }
            .pointerInput(Unit) {
                detectHorizontalDragGestures(
                    onDragStart = { onScrubStart() },
                    onDragEnd = { onScrubEnd(localFraction) },
                ) { change, _ ->
                    val f = (change.position.x / size.width).coerceIn(0f, 1f)
                    localFraction = f; onScrub(f)
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        Canvas(
            Modifier
                .fillMaxSize()
                .height(thickness)
                .clip(RoundedCornerShape(50)),
        ) {
            val h = thickness.toPx()
            val top = (size.height - h) / 2f
            val radius = CornerRadius(h / 2f)
            drawRoundRect(
                Color.White.copy(alpha = 0.28f),
                topLeft = Offset(0f, top),
                size = Size(size.width, h),
                cornerRadius = radius,
            )
            drawRoundRect(
                fill,
                topLeft = Offset(0f, top),
                size = Size(maxOf(h, size.width * localFraction.coerceIn(0f, 1f)), h),
                cornerRadius = radius,
            )
            val tickWidth = 1.5.dp.toPx()
            visibleTicks.forEach { tick ->
                drawRect(
                    Color.Black.copy(alpha = 0.65f),
                    topLeft = Offset(size.width * tick, top),
                    size = Size(tickWidth, h),
                )
            }
        }
    }
}
