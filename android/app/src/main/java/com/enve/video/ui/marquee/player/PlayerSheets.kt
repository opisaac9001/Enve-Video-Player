package com.enve.video.ui.marquee.player

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.FastRewind
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.providers.plex.PlexChapter
import com.enve.video.providers.plex.PlexMediaVersion
import com.enve.video.providers.plex.PlexVideoStream
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeFormat
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable

// Sheets use the theme palette because they render on a solid surface.

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MarqueeSheetScaffold(
    title: String,
    onDismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    val m = MarqueeTheme.palette
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = m.bg,
        contentColor = m.text,
    ) {
        Column(
            Modifier
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp)
                .padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Text(title, style = MarqueeType.display(22.sp, FontWeight.SemiBold), color = m.text)
            content()
        }
    }
}

@Composable
private fun SheetOptionRow(
    name: String,
    isSelected: Boolean,
    onClick: () -> Unit,
    leading: (@Composable () -> Unit)? = null,
    caption: String? = null,
    trailingCurrent: Boolean = false,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clip(RoundedCornerShape(Marquee.radiusInner))
            .background(if (isSelected) m.emberSoft else m.bgElevated)
            .border(
                1.dp,
                if (isSelected) m.ember.copy(alpha = 0.5f) else m.hairline,
                RoundedCornerShape(Marquee.radiusInner),
            )
            .clickable(interaction, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (leading != null) leading()
        Column(Modifier.weight(1f)) {
            Text(
                name,
                style = MarqueeType.ui(15.sp, if (isSelected) FontWeight.SemiBold else FontWeight.Normal),
                color = m.text,
            )
            if (caption != null) {
                Text(caption, style = MarqueeType.ui(12.sp), color = m.textSecondary)
            }
        }
        when {
            trailingCurrent -> Icon(Icons.Filled.PlayArrow, contentDescription = null, tint = m.ember, modifier = Modifier.size(16.dp))
            isSelected -> Icon(Icons.Filled.Check, contentDescription = null, tint = m.ember, modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun MarqueeTrackSheet(
    subtitleStreams: List<PlexVideoStream>,
    audioStreams: List<PlexVideoStream>,
    selectedSubtitleId: Int?,
    selectedAudioId: Int?,
    subtitleOffsetMillis: Int,
    onSelectSubtitle: (Int?) -> Unit,
    onSelectAudio: (Int) -> Unit,
    onAdjustSubtitleOffset: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    MarqueeSheetScaffold(title = "Audio & Subtitles", onDismiss = onDismiss) {
        if (subtitleStreams.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Overline("Subtitle Sync")
                Column(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(Marquee.radiusInner))
                        .background(m.bgElevated)
                        .border(1.dp, m.hairline, RoundedCornerShape(Marquee.radiusInner))
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("Offset", style = MarqueeType.ui(15.sp), color = m.text, modifier = Modifier.weight(1f))
                        Text(
                            formatSubtitleOffset(subtitleOffsetMillis),
                            style = MarqueeType.ui(15.sp).copy(fontFamily = FontFamily.Monospace),
                            color = m.textSecondary,
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SyncButton("Earlier", Icons.Filled.FastRewind, Modifier.weight(1f)) { onAdjustSubtitleOffset(-250) }
                        SyncButton("Reset", Icons.Filled.Refresh, Modifier.weight(1f)) { onAdjustSubtitleOffset(-subtitleOffsetMillis) }
                        SyncButton("Later", Icons.Filled.FastForward, Modifier.weight(1f)) { onAdjustSubtitleOffset(250) }
                    }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Overline("Subtitles")
                SheetOptionRow("Off", selectedSubtitleId == null, { onSelectSubtitle(null); onDismiss() })
                subtitleStreams.forEach { s ->
                    SheetOptionRow(s.displayTitle, selectedSubtitleId == s.id, { onSelectSubtitle(s.id); onDismiss() })
                }
            }
        }
        if (audioStreams.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Overline("Audio")
                audioStreams.forEach { s ->
                    SheetOptionRow(s.displayTitle, selectedAudioId == s.id, { onSelectAudio(s.id); onDismiss() })
                }
            }
        }
    }
}

@Composable
private fun SyncButton(label: String, icon: ImageVector, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier
            .pressable(interaction)
            .clip(RoundedCornerShape(50))
            .background(m.bgSunken)
            .border(1.dp, m.hairline, RoundedCornerShape(50))
            .clickable(interaction, indication = null, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 9.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = null, tint = m.text, modifier = Modifier.size(14.dp))
        Text(label, style = MarqueeType.ui(13.sp, FontWeight.Medium), color = m.text)
    }
}

@Composable
fun MarqueeChapterSheet(
    chapters: List<PlexChapter>,
    positionMs: Long,
    onSelect: (PlexChapter) -> Unit,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val currentId = chapters.firstOrNull { positionMs.toInt() >= it.startMillis && positionMs.toInt() < it.endMillis }?.index
    MarqueeSheetScaffold(title = "Chapters", onDismiss = onDismiss) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            chapters.forEach { ch ->
                SheetOptionRow(
                    name = ch.title,
                    isSelected = false,
                    onClick = { onSelect(ch) },
                    leading = {
                        Box(Modifier.width(60.dp)) {
                            Text(
                                MarqueeFormat.clock((ch.startMillis / 1000).toLong()),
                                style = MarqueeType.ui(12.sp, FontWeight.Medium).copy(fontFamily = FontFamily.Monospace),
                                color = m.textSecondary,
                            )
                        }
                    },
                    trailingCurrent = ch.index == currentId,
                )
            }
        }
    }
}

@Composable
fun MarqueeQualitySheet(
    selectedQuality: PlaybackQuality,
    onSelect: (PlaybackQuality) -> Unit,
    onDismiss: () -> Unit,
) {
    MarqueeSheetScaffold(title = "Quality", onDismiss = onDismiss) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            PlaybackQuality.entries.forEach { q ->
                SheetOptionRow(q.displayName, selectedQuality == q, { onSelect(q); onDismiss() })
            }
        }
    }
}

@Composable
fun MarqueeVersionSheet(
    versions: List<PlexMediaVersion>,
    selectedVersionId: String?,
    onSelect: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    MarqueeSheetScaffold(title = "Version", onDismiss = onDismiss) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            versions.forEach { v ->
                SheetOptionRow(v.displayTitle, selectedVersionId == v.id, { onSelect(v.id); onDismiss() })
            }
        }
    }
}

private fun formatSubtitleOffset(ms: Int): String {
    if (ms == 0) return "0.00s"
    val sign = if (ms > 0) "+" else "-"
    return "$sign${"%.2f".format(kotlin.math.abs(ms) / 1000f)}s"
}
