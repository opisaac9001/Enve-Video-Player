package com.enve.video.ui.marquee

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

sealed interface MarqueeChromeShape {
    data object Capsule : MarqueeChromeShape
    data object Circle : MarqueeChromeShape
    data class Rounded(val radius: Dp) : MarqueeChromeShape

    fun toShape(): Shape = when (this) {
        Capsule -> RoundedCornerShape(50)
        Circle -> CircleShape
        is Rounded -> RoundedCornerShape(radius)
    }
}

@Composable
fun MarqueeChrome(
    shape: MarqueeChromeShape,
    fill: Color,
    modifier: Modifier = Modifier,
    stroke: Color? = null,
    lifted: Boolean = false,
    content: @Composable BoxScope.() -> Unit = {},
) {
    val m = MarqueeTheme.palette
    val s = shape.toShape()
    val outline = if (stroke == m.hairline) m.outline else stroke
    Box(
        modifier
            .then(if (lifted) Modifier.flatEdge(s, m.outline) else Modifier)
            .clip(s)
            .background(fill)
            .then(if (outline != null) Modifier.border(Marquee.outlineWidth, outline, s) else Modifier),
        content = content,
    )
}

fun Modifier.flatEdge(shape: Shape, color: Color, depth: Dp = 3.dp): Modifier = drawBehind {
    translate(top = depth.toPx()) {
        drawOutline(shape.createOutline(size, layoutDirection, this), color)
    }
}

@Composable
fun ShelfLedge(modifier: Modifier = Modifier) {
    val m = MarqueeTheme.palette
    val shape = RoundedCornerShape(3.dp)
    Box(
        modifier
            .fillMaxWidth()
            .height(Marquee.ledgeHeight)
            .flatEdge(shape, Color.Black.copy(alpha = if (m.isInk) 0.35f else 0.12f), depth = 4.dp)
            .clip(shape)
            .background(m.wood)
            .border(1.dp, m.outline, shape)
            .clearAndSetSemantics {},
    ) {
        Box(Modifier.fillMaxWidth().height(2.dp).background(m.woodLip))
    }
}

@Composable
fun Modifier.pressable(interactionSource: InteractionSource): Modifier {
    val pressed by interactionSource.collectIsPressedAsState()
    val spec = if (LocalLowMotion.current) {
        snap<Float>()
    } else {
        spring<Float>(dampingRatio = 0.85f, stiffness = Spring.StiffnessHigh)
    }
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, spec, label = "pressScale")
    val alpha by animateFloatAsState(if (pressed) 0.85f else 1f, spec, label = "pressAlpha")
    return graphicsLayer {
        scaleX = scale
        scaleY = scale
        this.alpha = alpha
    }
}

@Composable
fun EmberButton(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    tint: Color? = null,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val fill = tint ?: m.ember
    val foreground = readableForeground(fill, dark = m.onEmber)
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier
            .pressable(interaction)
            .defaultMinSize(minHeight = 52.dp)
            .clip(RoundedCornerShape(50))
            .background(fill)
            .border(Marquee.outlineWidth, m.outline, RoundedCornerShape(50))
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = foreground, modifier = Modifier.size(19.dp))
        }
        Text(title, style = MarqueeType.ui(16.sp, FontWeight.SemiBold), color = foreground)
    }
}

@Composable
fun QuietButton(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier
            .pressable(interaction)
            .defaultMinSize(minHeight = 48.dp)
            .clip(RoundedCornerShape(50))
            .background(m.bgElevated)
            .border(Marquee.outlineWidth, m.outline, RoundedCornerShape(50))
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = m.text, modifier = Modifier.size(17.dp))
        }
        Text(title, style = MarqueeType.ui(15.sp, FontWeight.Medium), color = m.text)
    }
}

@Composable
fun MarqueeChip(
    title: String,
    isSelected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val haptic = LocalHapticFeedback.current
    val interaction = remember { MutableInteractionSource() }
    val shape = RoundedCornerShape(50)
    Box(
        modifier
            .pressable(interaction)
            .defaultMinSize(minHeight = 48.dp)
            .clip(shape)
            .background(if (isSelected) m.ember else m.bgElevated)
            .border(if (isSelected) Marquee.outlineWidth else 1.dp, if (isSelected) m.outline else m.hairline, shape)
            .selectable(selected = isSelected, interactionSource = interaction, indication = null, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                onClick()
            }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            title,
            style = MarqueeType.ui(14.sp, if (isSelected) FontWeight.SemiBold else FontWeight.Medium),
            color = if (isSelected) m.readableOnEmber else m.textSecondary,
        )
    }
}

@Composable
fun GlyphButton(
    icon: ImageVector,
    contentDescription: String?,
    modifier: Modifier = Modifier,
    size: Dp = 48.dp,
    glyphSize: Dp = 20.dp,
    prominent: Boolean = false,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier
            .pressable(interaction)
            .size(size)
            .clip(CircleShape)
            .background(if (prominent) m.ember else m.bgElevated)
            .border(Marquee.outlineWidth, m.outline, CircleShape)
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            icon,
            contentDescription = contentDescription,
            tint = if (prominent) m.readableOnEmber else m.text,
            modifier = Modifier.size(glyphSize),
        )
    }
}

@Composable
fun ShelfHeader(
    title: String,
    modifier: Modifier = Modifier,
    actionTitle: String? = null,
    action: (() -> Unit)? = null,
) {
    val m = MarqueeTheme.palette
    Row(
        modifier.fillMaxWidth().padding(horizontal = 24.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(width = 3.dp, height = 12.dp).background(m.ember, RoundedCornerShape(50)))
        Overline(title, Modifier.semantics { heading() })
        Spacer(Modifier.weight(1f))
        if (actionTitle != null && action != null) {
            val interaction = remember { MutableInteractionSource() }
            Text(
                actionTitle,
                style = MarqueeType.ui(13.sp, FontWeight.Medium),
                color = m.ember,
                modifier = Modifier
                    .pressable(interaction)
                    .defaultMinSize(minHeight = 48.dp)
                    .clickable(interaction, indication = null, role = Role.Button, onClick = action)
                    .wrapContentHeight(),
            )
        }
    }
}

@Composable
fun MarqueeEmpty(
    glyph: ImageVector,
    title: String,
    modifier: Modifier = Modifier,
    line: String? = null,
    actionTitle: String? = null,
    action: (() -> Unit)? = null,
    secondaryActionTitle: String? = null,
    secondaryAction: (() -> Unit)? = null,
) {
    val m = MarqueeTheme.palette
    Column(
        modifier
            .fillMaxWidth()
            .padding(vertical = 56.dp, horizontal = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        MarqueeChrome(
            shape = MarqueeChromeShape.Circle,
            fill = m.bgElevated,
            stroke = m.hairline,
            lifted = true,
            modifier = Modifier.padding(bottom = 4.dp).size(64.dp),
        ) {
            Icon(
                glyph,
                contentDescription = null,
                tint = m.textSecondary,
                modifier = Modifier.align(Alignment.Center).size(28.dp),
            )
        }
        Text(
            title,
            style = MarqueeType.display(20.sp),
            color = m.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.semantics { heading() },
        )
        if (line != null) {
            Text(
                line,
                style = MarqueeType.ui(14.sp),
                color = m.textSecondary,
                textAlign = TextAlign.Center,
            )
        }
        if (actionTitle != null && action != null) {
            Spacer(Modifier.height(4.dp))
            QuietButton(title = actionTitle, onClick = action)
        }
        if (secondaryActionTitle != null && secondaryAction != null) {
            QuietButton(title = secondaryActionTitle, onClick = secondaryAction)
        }
    }
}

object MarqueeFormat {
    fun duration(seconds: Long): String {
        val total = seconds.coerceAtLeast(0)
        val hours = total / 3600
        val minutes = (total % 3600) / 60
        return if (hours > 0) "${hours}h ${minutes}m" else "${minutes}m"
    }

    fun remaining(seconds: Long): String = duration(seconds) + " left"

    fun clock(seconds: Long): String {
        val total = seconds.coerceAtLeast(0)
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
    }
}
