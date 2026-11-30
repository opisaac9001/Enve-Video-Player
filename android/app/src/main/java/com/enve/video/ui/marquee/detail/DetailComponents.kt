package com.enve.video.ui.marquee.detail

import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeArtwork
import com.enve.video.ui.marquee.MarqueeFormat
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable

// Shared episode row: 16:9 thumb with Filmstrip progress + watched state,
// SxEy overline, title, runtime (remaining while in progress). Season lists
// and the show Up Next card.
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun EpisodeRow(
    episode: PlexEpisode,
    imageUrl: String?,
    modifier: Modifier = Modifier,
    tint: Color? = null,
    onToggleWatched: (() -> Unit)? = null,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val accent = tint ?: m.ember
    val interaction = remember { MutableInteractionSource() }
    var showMenu by remember { mutableStateOf(false) }
    val progress = if (episode.hasResume) {
        val off = episode.viewOffsetMillis ?: 0
        val dur = episode.durationMillis ?: 1
        minOf(1f, off.toFloat() / dur)
    } else {
        null
    }
    if (onToggleWatched != null) {
        DropdownMenu(expanded = showMenu, onDismissRequest = { showMenu = false }) {
            DropdownMenuItem(
                text = { Text(if (episode.isWatched) "Mark Unwatched" else "Mark Watched") },
                onClick = { showMenu = false; onToggleWatched() },
            )
        }
    }
    Row(
        modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clip(RoundedCornerShape(Marquee.radiusPoster))
            .combinedClickable(
                interaction,
                indication = null,
                onClick = onClick,
                onLongClick = onToggleWatched?.let { { showMenu = true } },
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        MarqueeArtwork(
            imageUrl = imageUrl,
            placeholderGlyph = Icons.Outlined.SmartDisplay,
            progress = progress,
            isWatched = episode.isWatched,
            shadowed = false,
            modifier = Modifier.size(width = 112.dp, height = 63.dp),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            if (episode.seasonEpisodeLabel.isNotEmpty()) {
                Overline(episode.seasonEpisodeLabel)
            }
            Text(
                episode.title,
                style = MarqueeType.ui(15.sp, FontWeight.SemiBold),
                color = m.text,
                maxLines = 2,
            )
            episode.durationMillis?.let { dur ->
                val line = if (episode.hasResume) {
                    MarqueeFormat.remaining(((dur - (episode.viewOffsetMillis ?: 0)) / 1000).toLong())
                } else {
                    MarqueeFormat.duration((dur / 1000).toLong())
                }
                Text(
                    line,
                    style = MarqueeType.ui(12.sp),
                    color = if (episode.hasResume) accent else m.textTertiary,
                    maxLines = 1,
                )
            }
        }
        Icon(Icons.Filled.PlayArrow, contentDescription = null, tint = accent, modifier = Modifier.size(20.dp))
    }
}
