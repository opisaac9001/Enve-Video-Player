package com.enve.video.ui.marquee

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.Album
import androidx.compose.material.icons.outlined.SmartDisplay
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

private fun Modifier.tileSemantics(
    title: String,
    subtitle: String?,
    isWatched: Boolean,
    progress: Float?,
    onClick: (() -> Unit)?,
): Modifier {
    val state = when {
        isWatched -> "Watched"
        progress != null && progress > 0.001f -> "${(progress * 100).toInt()}% watched"
        else -> null
    }
    val label = listOfNotNull(title, subtitle, state).joinToString(", ")
    return clearAndSetSemantics {
        contentDescription = label
        if (onClick != null) {
            role = Role.Button
            onClick { onClick(); true }
        }
    }
}

@Composable
fun PosterTile(
    title: String,
    imageUrl: String?,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    progress: Float? = null,
    isWatched: Boolean = false,
    showsUnwatchedDot: Boolean = false,
    width: Dp = 120.dp,
    shadowed: Boolean = true,
    onClick: (() -> Unit)? = null,
    onToggleWatched: (() -> Unit)? = null,
) {
    val m = MarqueeTheme.palette
    Column(modifier.width(width).tileSemantics(title, subtitle, isWatched, progress, onClick)) {
        MarqueeArtwork(
            imageUrl = imageUrl,
            placeholderGlyph = Icons.Outlined.Album,
            progress = progress,
            isWatched = isWatched,
            showsUnwatchedDot = showsUnwatchedDot,
            shadowed = shadowed,
            onClick = onClick,
            onToggleWatched = onToggleWatched,
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(2f / 3f),
        )
        Text(
            title,
            style = MarqueeType.ui(13.sp, FontWeight.Medium),
            color = m.text,
            maxLines = 2,
            modifier = Modifier.padding(top = 6.dp, start = 2.dp, end = 2.dp),
        )
        if (subtitle != null) {
            Text(
                subtitle,
                style = MarqueeType.ui(11.sp),
                color = m.textSecondary,
                maxLines = 1,
                modifier = Modifier.padding(top = 2.dp, start = 2.dp, end = 2.dp),
            )
        }
    }
}

@Composable
fun BackdropTile(
    title: String,
    imageUrl: String?,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    progress: Float? = null,
    isWatched: Boolean = false,
    showsUnwatchedDot: Boolean = false,
    width: Dp = 220.dp,
    shadowed: Boolean = true,
    onClick: (() -> Unit)? = null,
    onToggleWatched: (() -> Unit)? = null,
) {
    val m = MarqueeTheme.palette
    Column(modifier.width(width).tileSemantics(title, subtitle, isWatched, progress, onClick)) {
        MarqueeArtwork(
            imageUrl = imageUrl,
            placeholderGlyph = Icons.Outlined.SmartDisplay,
            progress = progress,
            isWatched = isWatched,
            showsUnwatchedDot = showsUnwatchedDot,
            shadowed = shadowed,
            onClick = onClick,
            onToggleWatched = onToggleWatched,
            modifier = Modifier.width(width).height(width * 9f / 16f),
        )
        Text(
            title,
            style = MarqueeType.ui(13.sp, FontWeight.Medium),
            color = m.text,
            maxLines = 1,
            modifier = Modifier.padding(top = 6.dp, start = 2.dp, end = 2.dp),
        )
        if (subtitle != null) {
            Text(
                subtitle,
                style = MarqueeType.ui(11.sp),
                color = m.textSecondary,
                maxLines = 1,
                modifier = Modifier.padding(top = 2.dp, start = 2.dp, end = 2.dp),
            )
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MarqueeArtwork(
    imageUrl: String?,
    placeholderGlyph: ImageVector,
    modifier: Modifier = Modifier,
    progress: Float? = null,
    isWatched: Boolean = false,
    showsUnwatchedDot: Boolean = false,
    shadowed: Boolean = true,
    onClick: (() -> Unit)? = null,
    onToggleWatched: (() -> Unit)? = null,
) {
    val m = MarqueeTheme.palette
    val shape = RoundedCornerShape(Marquee.radiusPoster)
    var showMenu by remember { mutableStateOf(false) }
    val shadowTint = Color.Black.copy(alpha = if (m.isInk) 0.45f else 0.18f)
    Box(
        modifier
            .then(
                if (shadowed) {
                    Modifier.shadow(8.dp, shape, clip = false, ambientColor = shadowTint, spotColor = shadowTint)
                } else {
                    Modifier
                },
            )
            .drawBehind {
                if (size.height > size.width) {
                    val inset = 2.dp.toPx()
                    val spine = 5.dp.toPx()
                    drawRoundRect(
                        color = m.caseShell,
                        topLeft = Offset(-spine, -inset),
                        size = Size(size.width + spine + inset, size.height + inset * 2),
                        cornerRadius = CornerRadius((Marquee.radiusPoster + 2.dp).toPx()),
                    )
                    drawLine(
                        color = m.cream.copy(alpha = 0.25f),
                        start = Offset(-spine + inset, 10.dp.toPx()),
                        end = Offset(-spine + inset, size.height - 10.dp.toPx()),
                        strokeWidth = 1.dp.toPx(),
                        cap = StrokeCap.Round,
                    )
                }
            }
            .clip(shape)
            .background(m.bgElevated)
            .then(
                if (onClick != null) {
                    Modifier.combinedClickable(
                        onClick = onClick,
                        onLongClick = { if (onToggleWatched != null) showMenu = true },
                    )
                } else {
                    Modifier
                },
            ),
    ) {
        Icon(
            placeholderGlyph,
            contentDescription = null,
            tint = m.textTertiary,
            modifier = Modifier.align(Alignment.Center).size(28.dp),
        )
        AsyncImage(
            model = imageUrl,
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
        )
        if (isWatched) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0.5f to Color.Transparent,
                            1f to Color.Black.copy(alpha = 0.55f),
                        ),
                    ),
            )
            Icon(
                Icons.Filled.CheckCircle,
                contentDescription = "Watched",
                tint = Color.White,
                modifier = Modifier.align(Alignment.BottomEnd).padding(6.dp).size(16.dp),
            )
        }
        if (showsUnwatchedDot && !isWatched) {
            Box(
                Modifier
                    .align(Alignment.TopEnd)
                    .padding(7.dp)
                    .size(9.dp)
                    .background(m.ember, CircleShape)
                    .semantics { contentDescription = "Unwatched" },
            )
        }
        if (progress != null && progress > 0.001f) {
            Filmstrip(
                progress = progress,
                tint = m.ember,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp)
                    .padding(bottom = 6.dp)
                    .semantics { contentDescription = "${(progress * 100).toInt()}% watched" },
            )
        }
        Box(Modifier.fillMaxSize().border(Marquee.outlineWidth, m.outline, shape))
        if (onToggleWatched != null) {
            DropdownMenu(expanded = showMenu, onDismissRequest = { showMenu = false }) {
                DropdownMenuItem(
                    text = { Text(if (isWatched) "Mark as Unwatched" else "Mark as Watched") },
                    onClick = {
                        showMenu = false
                        onToggleWatched()
                    },
                )
            }
        }
    }
}
