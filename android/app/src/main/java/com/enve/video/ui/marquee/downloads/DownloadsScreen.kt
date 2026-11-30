package com.enve.video.ui.marquee.downloads

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.ArrowCircleDown
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.core.downloads.DownloadRecord
import com.enve.video.core.downloads.DownloadStatus
import com.enve.video.core.model.ServerConnection
import com.enve.video.ui.MediaRoutes
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.downloads.DownloadsViewModel
import com.enve.video.ui.files.FilesViewModel
import com.enve.video.ui.marquee.Filmstrip
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeArtwork
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.marquee.readableColumn
import com.enve.video.ui.settings.ProviderIcon
import com.enve.video.ui.settings.brandColor

private const val DOWNLOAD_THUMBNAIL_WIDTH = 224
private const val DOWNLOAD_THUMBNAIL_HEIGHT = 126

// Downloads — offline library merged with the file-browser sources: Browse Files
// section over the offline Downloads section, per-status rows with retry, delete-confirm.
@Composable
fun DownloadsScreen(
    navController: NavController,
    viewModel: DownloadsViewModel = hiltViewModel(),
    filesViewModel: FilesViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val downloads by viewModel.downloads.collectAsStateWithLifecycle()
    val sources by filesViewModel.connections.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current
    var pendingDelete by remember { mutableStateOf<DownloadRecord?>(null) }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("Downloads", style = MarqueeType.screenTitle, color = m.text)
                Spacer(Modifier.weight(1f))
                GlyphButton(
                    Icons.Outlined.Settings,
                    contentDescription = "Settings",
                    onClick = { navController.navigate("settings") },
                )
            }

            if (sources.isEmpty() && downloads.isEmpty()) {
                MarqueeEmpty(
                    glyph = Icons.Outlined.ArrowCircleDown,
                    title = "Nothing here yet",
                    line = "Add a local or network source from Settings → Add a Source, or download a movie or episode for offline playback.",
                )
                return@Column
            }

            Column(
                Modifier
                    .fillMaxHeight()
                    .readableColumn()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 24.dp)
                    .padding(bottom = bottomInset + 16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                if (sources.isNotEmpty()) {
                    Overline("Browse Files", Modifier.padding(top = 4.dp))
                    sources.forEach { connection ->
                        SourceRow(connection) { navController.navigate("folder/${connection.id}") }
                    }
                    Spacer(Modifier.size(8.dp))
                }

                Overline("Downloads", Modifier.padding(top = 4.dp))
                if (downloads.isEmpty()) {
                    Text(
                        "Downloaded movies and episodes appear here for offline playback.",
                        style = MarqueeType.ui(13.sp),
                        color = m.textSecondary,
                    )
                } else {
                    val sortedDownloads = remember(downloads) { downloads.sortedBy { it.status.ordinal } }
                    sortedDownloads.forEach { record ->
                        DownloadRow(
                            record = record,
                            imageUrl = viewModel.imageURL(record, DOWNLOAD_THUMBNAIL_WIDTH, DOWNLOAD_THUMBNAIL_HEIGHT),
                            onPlay = {
                                if (record.status == DownloadStatus.COMPLETED) {
                                    navController.navigate(
                                        MediaRoutes.player(record.connectionId, record.ratingKey, record.title),
                                    )
                                }
                            },
                            onRetry = { viewModel.retry(record.connectionId, record.ratingKey) },
                            onDelete = { pendingDelete = record },
                        )
                    }
                }
            }
        }
    }

    pendingDelete?.let { record ->
        val inProgress = record.status == DownloadStatus.PENDING || record.status == DownloadStatus.DOWNLOADING
        AlertDialog(
            onDismissRequest = { pendingDelete = null },
            title = { Text(if (inProgress) "Cancel download?" else "Delete download?") },
            text = {
                Text(
                    if (inProgress) "“${record.title}” is still downloading. Stop and remove it?"
                    else "“${record.title}” will be removed from this device. You can download it again later.",
                )
            },
            confirmButton = {
                TextButton(onClick = { viewModel.cancel(record.connectionId, record.ratingKey); pendingDelete = null }) {
                    Text(if (inProgress) "Cancel Download" else "Delete", color = m.statusError)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingDelete = null }) { Text("Keep", color = m.ember) }
            },
        )
    }
}

@Composable
private fun SourceRow(connection: ServerConnection, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    MarqueeChrome(
        shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
        fill = m.bgElevated,
        stroke = m.hairline,
        modifier = Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clickable(interaction, indication = null, onClick = onClick),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier.size(36.dp).clip(RoundedCornerShape(9.dp))
                    .background(connection.type.brandColor.copy(alpha = 0.15f)),
                contentAlignment = Alignment.Center,
            ) {
                ProviderIcon(connection.type, size = 20.dp)
            }
            Text(
                connection.name,
                style = MarqueeType.ui(16.sp, FontWeight.Medium),
                color = m.text,
                maxLines = 1,
                modifier = Modifier.weight(1f),
            )
            Text(connection.type.displayName, style = MarqueeType.ui(12.sp), color = m.textTertiary)
            Icon(
                Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                contentDescription = null,
                tint = m.textTertiary,
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

@Composable
private fun DownloadRow(
    record: DownloadRecord,
    imageUrl: String?,
    onPlay: () -> Unit,
    onRetry: () -> Unit,
    onDelete: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    val playable = record.status == DownloadStatus.COMPLETED
    Row(
        Modifier
            .fillMaxWidth()
            .then(if (playable) Modifier.pressable(interaction) else Modifier)
            .clip(RoundedCornerShape(Marquee.radiusInner))
            .clickable(interaction, indication = null, enabled = playable, onClick = onPlay)
            .padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        MarqueeArtwork(
            imageUrl = imageUrl,
            placeholderGlyph = Icons.Filled.PlayArrow,
            shadowed = false,
            modifier = Modifier.size(width = 112.dp, height = 63.dp),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(
                record.title,
                style = MarqueeType.ui(15.sp, FontWeight.SemiBold),
                color = m.text,
                maxLines = 1,
            )
            record.subtitle?.let {
                Text(it, style = MarqueeType.ui(12.sp), color = m.textSecondary, maxLines = 1)
            }
            when (record.status) {
                DownloadStatus.COMPLETED ->
                    Text("Ready to watch", style = MarqueeType.ui(12.sp, FontWeight.Medium), color = m.statusOK)
                DownloadStatus.FAILED ->
                    Text(
                        record.statusMessage ?: "Download failed",
                        style = MarqueeType.ui(12.sp, FontWeight.Medium),
                        color = m.statusError,
                        maxLines = 2,
                    )
                DownloadStatus.PENDING ->
                    Text(record.statusMessage ?: "Queued…", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                DownloadStatus.DOWNLOADING -> {
                    Filmstrip(
                        progress = record.progress,
                        tint = m.ember,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Text(
                        "${(record.progress * 100).toInt()}%",
                        style = MarqueeType.ui(12.sp),
                        color = m.textTertiary,
                    )
                }
            }
        }
        if (playable) {
            Icon(Icons.Filled.PlayArrow, contentDescription = null, tint = m.ember, modifier = Modifier.size(20.dp))
        }
        if (record.status == DownloadStatus.FAILED) {
            GlyphButton(
                Icons.Filled.Refresh,
                contentDescription = "Retry Download",
                size = 36.dp,
                glyphSize = 16.dp,
                onClick = onRetry,
            )
        }
        GlyphButton(
            Icons.Filled.Close,
            contentDescription = "Remove",
            size = 36.dp,
            glyphSize = 16.dp,
            onClick = onDelete,
        )
    }
}
