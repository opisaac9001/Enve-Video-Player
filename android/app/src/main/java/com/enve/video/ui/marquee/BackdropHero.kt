package com.enve.video.ui.marquee

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

@Composable
fun BackdropHero(
    title: String,
    imageUrl: String?,
    modifier: Modifier = Modifier,
    overline: String? = null,
    meta: List<String> = emptyList(),
    height: Dp = 400.dp,
    accessory: @Composable ColumnScope.() -> Unit = {},
) {
    val m = MarqueeTheme.palette
    // Light themes need a stronger scrim to keep text legible over bright artwork.
    val scrim = if (m.isInk) {
        Brush.verticalGradient(
            0f to Color.Transparent,
            0.62f to m.bg.copy(alpha = 0.55f),
            1f to m.bg,
        )
    } else {
        Brush.verticalGradient(
            0f to Color.Transparent,
            0.42f to m.bg.copy(alpha = 0.45f),
            0.72f to m.bg.copy(alpha = 0.85f),
            1f to m.bg,
        )
    }
    Box(modifier.fillMaxWidth().height(height)) {
        Box(Modifier.fillMaxSize().background(m.bgElevated)) {
            Icon(
                Icons.Outlined.Movie,
                contentDescription = null,
                tint = m.textTertiary,
                modifier = Modifier.align(Alignment.Center).size(44.dp),
            )
            AsyncImage(
                model = imageUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
        Box(Modifier.fillMaxSize().background(scrim))
        Column(
            Modifier
                .align(Alignment.BottomStart)
                .padding(horizontal = 24.dp)
                .padding(bottom = 20.dp),
            verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(10.dp),
        ) {
            if (overline != null) {
                Overline(overline)
            }
            Text(
                title,
                style = MarqueeType.display(30.sp),
                color = m.text,
                maxLines = 2,
            )
            if (meta.isNotEmpty()) {
                MetaStrip(meta)
            }
            accessory()
        }
    }
}

@Composable
fun MetaStrip(items: List<String>, modifier: Modifier = Modifier) {
    val m = MarqueeTheme.palette
    Row(
        modifier,
        horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        items.forEachIndexed { index, item ->
            if (index > 0) {
                Box(Modifier.size(2.5.dp).background(m.textTertiary, CircleShape))
            }
            Text(
                item,
                style = MarqueeType.ui(12.sp, FontWeight.Medium),
                color = m.textSecondary,
                maxLines = 1,
            )
        }
    }
}
