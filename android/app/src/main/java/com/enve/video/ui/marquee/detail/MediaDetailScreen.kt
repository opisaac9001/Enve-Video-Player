package com.enve.video.ui.marquee.detail

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.DownloadDone
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import coil.compose.AsyncImage
import com.enve.video.core.downloads.DownloadRecord
import com.enve.video.core.downloads.DownloadStatus
import com.enve.video.core.providers.MediaMetadataMatch
import com.enve.video.providers.plex.PlexCastMember
import com.enve.video.providers.plex.PlexFullMetadata
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexSeason
import com.enve.video.ui.MediaRoutes
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.detail.DetailViewModel
import com.enve.video.ui.marquee.AmbientColorStore
import com.enve.video.ui.marquee.BackdropHero
import com.enve.video.ui.marquee.EmberButton
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.LocalPlayerCurtain
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeFormat
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.QuietButton
import com.enve.video.ui.marquee.ScreenGlow
import com.enve.video.ui.marquee.ShelfHeader
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.openHubItem

@Composable
fun MediaDetailScreen(
    navController: NavController,
    connectionId: String,
    ratingKey: String,
    viewModel: DetailViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current
    val context = LocalContext.current
    val launchPlayer = LocalPlayerCurtain.current
    var showMetadataMatch by remember { mutableStateOf(false) }
    var selectedVersionId by remember(connectionId, ratingKey) { mutableStateOf<String?>(null) }
    var showVersions by remember { mutableStateOf(false) }
    LaunchedEffect(state.fullMeta?.selectedMediaVersionId) {
        selectedVersionId = state.fullMeta?.selectedMediaVersionId
    }

    LaunchedEffect(connectionId, ratingKey) { viewModel.loadItem(connectionId, ratingKey) }

    var ambient by remember { mutableStateOf<Color?>(null) }
    LaunchedEffect(state.item?.id, m.ember) {
        state.item?.let { item ->
            val url = viewModel.imageURL(item.wideArtKey ?: item.thumbnailKey, 400, 225)
            ambient = AmbientColorStore.resolve(context, item.id, url, m.ember)
        }
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        if (state.item != null) {
            ScreenGlow(
                tint = ambient ?: m.ember,
                breathe = false,
                intensity = 0.5f,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(500.dp)
                    .offset(y = (-140).dp),
            )
        }
        when {
            state.isLoading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = m.ember)
            }
            state.errorText != null -> Column(Modifier.fillMaxSize().statusBarsPadding()) {
                MarqueeEmpty(
                    glyph = Icons.Outlined.WarningAmber,
                    title = "Something's off",
                    line = state.errorText ?: "",
                )
            }
            else -> state.item?.let { item ->
                Column(
                    Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(bottom = bottomInset + 16.dp),
                ) {
                    DetailHero(item = item, viewModel = viewModel)
                    Spacer(Modifier.height(16.dp))
                    ActionRow(
                        item = item,
                        state = state,
                        ambient = ambient,
                        connectionId = connectionId,
                        ratingKey = ratingKey,
                        navController = navController,
                        launchPlayer = launchPlayer,
                        viewModel = viewModel,
                        selectedVersionId = selectedVersionId,
                    )
                    if (item is PlexHubItem.Movie && state.fullMeta?.mediaVersions.orEmpty().size > 1) {
                        val versions = state.fullMeta!!.mediaVersions
                        val selected = versions.firstOrNull { it.id == selectedVersionId } ?: versions.first()
                        Box(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 10.dp)) {
                            QuietButton("Version: ${selected.displayTitle}", Modifier.fillMaxWidth()) { showVersions = true }
                            DropdownMenu(expanded = showVersions, onDismissRequest = { showVersions = false }) {
                                versions.forEach { version ->
                                    DropdownMenuItem(
                                        text = { Text(version.displayTitle) },
                                        onClick = { selectedVersionId = version.id; showVersions = false },
                                        leadingIcon = if (version.id == selected.id) {
                                            { Icon(Icons.Filled.CheckCircle, contentDescription = "Selected") }
                                        } else null,
                                    )
                                }
                            }
                        }
                    }
                    if (state.supportsMetadataMatching) {
                        Spacer(Modifier.height(10.dp))
                        QuietButton(
                            title = "Match Metadata",
                            modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp),
                            icon = Icons.Outlined.Edit,
                        ) {
                            showMetadataMatch = true
                            viewModel.startMetadataMatch()
                        }
                    }

                    if (item is PlexHubItem.Show) {
                        state.nextUp?.let { next ->
                            Spacer(Modifier.height(20.dp))
                            Column(
                                Modifier.padding(horizontal = 24.dp),
                                verticalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                Overline("Up Next")
                                MarqueeChrome(
                                    shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
                                    fill = m.bgElevated,
                                    stroke = m.hairline,
                                ) {
                                    EpisodeRow(
                                        episode = next,
                                        imageUrl = viewModel.imageURL(next.thumbPath, 200, 112),
                                        tint = ambient,
                                        modifier = Modifier.padding(10.dp),
                                    ) {
                                        launchPlayer(
                                            MediaRoutes.player(connectionId, next.ratingKey, next.grandparentTitle ?: next.title),
                                        )
                                    }
                                }
                            }
                        }
                    }

                    val summary = when (item) {
                        is PlexHubItem.Movie -> item.movie.summary
                        is PlexHubItem.Show -> item.show.summary
                        is PlexHubItem.Episode -> item.episode.summary
                    }
                    if (!summary.isNullOrEmpty()) {
                        Spacer(Modifier.height(20.dp))
                        Text(
                            summary,
                            style = MarqueeType.ui(15.sp).copy(lineHeight = 22.sp),
                            color = m.textSecondary,
                            modifier = Modifier.padding(horizontal = 24.dp),
                        )
                    }

                    if (item is PlexHubItem.Episode) {
                        if (state.prevEpisode != null || state.nextEpisode != null) {
                            Spacer(Modifier.height(20.dp))
                            Row(
                                Modifier.fillMaxWidth().padding(horizontal = 24.dp),
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                state.prevEpisode?.let { prev ->
                                    QuietButton("← ${prev.seasonEpisodeLabel}", Modifier.weight(1f)) {
                                        navController.openHubItem(connectionId, prev.ratingKey)
                                    }
                                }
                                state.nextEpisode?.let { next ->
                                    QuietButton("${next.seasonEpisodeLabel} →", Modifier.weight(1f)) {
                                        navController.openHubItem(connectionId, next.ratingKey)
                                    }
                                }
                            }
                        }
                        Spacer(Modifier.height(16.dp))
                        Column(
                            Modifier.padding(horizontal = 24.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            item.episode.grandparentRatingKey?.let { showKey ->
                                BreadcrumbRow(
                                    icon = Icons.Outlined.Tv,
                                    label = "Go to Show",
                                    value = item.episode.grandparentTitle ?: "Show",
                                ) { navController.openHubItem(connectionId, showKey) }
                            }
                            item.episode.parentRatingKey?.let { seasonKey ->
                                BreadcrumbRow(
                                    icon = Icons.Outlined.VideoLibrary,
                                    label = "Go to Season",
                                    value = item.episode.parentTitle ?: "Season ${item.episode.parentIndex ?: ""}",
                                ) {
                                    navController.navigate(
                                        MediaRoutes.season(connectionId, seasonKey, item.episode.parentTitle ?: "Season"),
                                    )
                                }
                            }
                        }
                    }

                    if (item is PlexHubItem.Show || item is PlexHubItem.Episode) {
                        state.library?.let { library ->
                            Spacer(Modifier.height(12.dp))
                            Box(Modifier.padding(horizontal = 24.dp)) {
                                BreadcrumbRow(
                                    icon = Icons.Outlined.VideoLibrary,
                                    label = "Go to Library",
                                    value = library.title,
                                ) {
                                    navController.navigate(MediaRoutes.library(
                                        connectionId, library.id, library.kind, library.title,
                                    ))
                                }
                            }
                        }
                    }

                    if (item is PlexHubItem.Show && state.seasons.isNotEmpty()) {
                        Spacer(Modifier.height(24.dp))
                        SeasonsList(
                            seasons = state.seasons,
                            viewModel = viewModel,
                            onOpen = { season ->
                                navController.navigate(MediaRoutes.season(connectionId, season.ratingKey, season.title))
                            },
                        )
                    }

                    MetadataSection(item = item, meta = state.fullMeta, imageURL = { path -> viewModel.imageURL(path, 120, 120) })
                }
            }
        }
        GlyphButton(
            Icons.AutoMirrored.Outlined.ArrowBack,
            contentDescription = "Back",
            modifier = Modifier
                .align(Alignment.TopStart)
                .statusBarsPadding()
                .padding(start = 16.dp, top = 8.dp),
            onClick = { navController.popBackStack() },
        )
    }
    if (showMetadataMatch) {
        MetadataMatchDialog(
            query = state.metadataQuery,
            matches = state.metadataMatches,
            searching = state.metadataSearching,
            error = state.metadataError,
            onSearch = viewModel::searchMetadata,
            onApply = {
                showMetadataMatch = false
                viewModel.applyMetadataMatch(it)
            },
            onClear = {
                showMetadataMatch = false
                viewModel.clearMetadataMatch()
            },
            onDismiss = { showMetadataMatch = false },
        )
    }
}

@Composable
private fun MetadataMatchDialog(
    query: String,
    matches: List<MediaMetadataMatch>,
    searching: Boolean,
    error: String?,
    onSearch: (String) -> Unit,
    onApply: (MediaMetadataMatch) -> Unit,
    onClear: () -> Unit,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    var editedQuery by remember(query) { mutableStateOf(query) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Match Metadata") },
        text = {
            Column(
                Modifier.heightIn(max = 560.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                OutlinedTextField(
                    value = editedQuery,
                    onValueChange = { editedQuery = it },
                    label = { Text("Movie or series title") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    trailingIcon = {
                        TextButton(
                            enabled = editedQuery.isNotBlank() && !searching,
                            onClick = { onSearch(editedQuery) },
                        ) { Text("Search") }
                    },
                )
                when {
                    searching -> Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                        Text("Searching Radarr and Sonarr…", color = m.textSecondary)
                    }
                    error != null -> Text(error, color = m.textSecondary)
                }
                LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(matches, key = { "${it.kind}:${it.id}" }) { match ->
                        val interaction = remember { MutableInteractionSource() }
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .border(Marquee.outlineWidth, m.outline, RoundedCornerShape(12.dp))
                                .clickable(interaction, indication = null) { onApply(match) }
                                .padding(10.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            AsyncImage(
                                model = match.posterUrl,
                                contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .size(width = 56.dp, height = 82.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(m.bgSunken),
                            )
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(
                                    match.title,
                                    style = MarqueeType.ui(15.sp, FontWeight.SemiBold),
                                    color = m.text,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    listOfNotNull(
                                        match.year?.toString(),
                                        match.kind.name.lowercase().replaceFirstChar { it.titlecase() },
                                    ).joinToString(" · "),
                                    style = MarqueeType.ui(12.sp),
                                    color = m.textSecondary,
                                )
                                Text(match.source, style = MarqueeType.ui(11.sp), color = m.ember)
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onClear) { Text("Use Filename") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Close") }
        },
    )
}

@Composable
private fun DetailHero(item: PlexHubItem, viewModel: DetailViewModel) {
    val artKey = item.wideArtKey ?: item.thumbnailKey
    val meta = buildList {
        val year = when (item) {
            is PlexHubItem.Movie -> item.movie.year
            is PlexHubItem.Show -> item.show.year
            is PlexHubItem.Episode -> null
        }
        year?.let { add("$it") }
        val duration = when (item) {
            is PlexHubItem.Movie -> item.movie.durationMillis
            is PlexHubItem.Episode -> item.episode.durationMillis
            else -> null
        }
        duration?.let { add(MarqueeFormat.duration((it / 1000).toLong())) }
        if (item is PlexHubItem.Show) {
            item.show.childCount?.let { add("$it season${if (it == 1) "" else "s"}") }
        }
        if (item.isWatched) add("Watched")
    }
    BackdropHero(
        title = if (item is PlexHubItem.Episode) {
            "${item.episode.seasonEpisodeLabel} — ${item.episode.title}"
        } else {
            item.title
        },
        imageUrl = viewModel.imageURL(artKey, 1200, 675),
        overline = (item as? PlexHubItem.Episode)?.episode?.grandparentTitle,
        meta = meta,
        height = 380.dp,
    )
}

@Composable
private fun ActionRow(
    item: PlexHubItem,
    state: com.enve.video.ui.detail.DetailUiState,
    ambient: Color?,
    connectionId: String,
    ratingKey: String,
    navController: NavController,
    launchPlayer: (String) -> Unit,
    viewModel: DetailViewModel,
    selectedVersionId: String?,
) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val playKey = when (item) {
            is PlexHubItem.Show -> state.nextUp?.ratingKey
            else -> item.ratingKey
        }
        val playTitle = when (item) {
            is PlexHubItem.Show -> state.nextUp?.let { it.grandparentTitle ?: item.title } ?: item.title
            else -> item.title
        }
        val resume = when (item) {
            is PlexHubItem.Movie -> item.movie.hasResume
            is PlexHubItem.Episode -> item.episode.hasResume
            is PlexHubItem.Show -> state.nextUp?.hasResume ?: false
        }
        val next = state.nextUp
        val label = when {
            item is PlexHubItem.Show && next != null -> "Play ${next.seasonEpisodeLabel}"
            resume -> "Resume"
            else -> "Play"
        }
        EmberButton(
            title = label,
            icon = Icons.Filled.PlayArrow,
            tint = if (playKey != null) ambient else m.bgElevated,
            modifier = Modifier.weight(1f),
        ) {
            playKey?.let { launchPlayer(MediaRoutes.player(connectionId, it, playTitle, selectedVersionId)) }
        }
        GlyphButton(
            icon = if (item.isWatched) Icons.Filled.CheckCircle else Icons.Outlined.CheckCircle,
            contentDescription = "Toggle watched",
            size = 52.dp,
            glyphSize = 22.dp,
            prominent = item.isWatched,
        ) {
            viewModel.toggleWatched(connectionId, item.ratingKey, item.isWatched)
        }
        if (item is PlexHubItem.Show) {
            GlyphButton(
                Icons.Filled.Shuffle,
                contentDescription = "Play random",
                size = 52.dp,
                glyphSize = 22.dp,
            ) {
                viewModel.playRandomEpisode(connectionId, item.ratingKey) { ep ->
                    launchPlayer(MediaRoutes.player(connectionId, ep.ratingKey, ep.grandparentTitle ?: ep.title))
                }
            }
        } else if (state.supportsDownload) {
            val downloads by viewModel.downloadStore.downloads.collectAsStateWithLifecycle()
            val record = downloads.firstOrNull { it.connectionId == connectionId && it.ratingKey == item.ratingKey }
            var confirmRemoval by remember(item.id) { mutableStateOf(false) }
            DownloadGlyph(record) {
                if (record?.status == DownloadStatus.COMPLETED) confirmRemoval = true
                else viewModel.download(item)
            }
            if (confirmRemoval) {
                AlertDialog(
                    onDismissRequest = { confirmRemoval = false },
                    title = { Text("Delete download?") },
                    text = { Text("“${item.title}” will be removed from this device. You can download it again later.") },
                    confirmButton = {
                        TextButton(onClick = { confirmRemoval = false; viewModel.download(item) }) { Text("Delete") }
                    },
                    dismissButton = { TextButton(onClick = { confirmRemoval = false }) { Text("Keep") } },
                )
            }
        }
    }
}

@Composable
private fun DownloadGlyph(record: DownloadRecord?, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    when (record?.status) {
        DownloadStatus.COMPLETED -> GlyphButton(
            Icons.Filled.DownloadDone,
            contentDescription = "Delete Download",
            size = 52.dp,
            glyphSize = 22.dp,
            prominent = true,
            onClick = onClick,
        )
        DownloadStatus.DOWNLOADING, DownloadStatus.PENDING -> Box(
            Modifier
                .size(52.dp)
                .semantics { contentDescription = "Cancel Download" }
                .clickable(onClickLabel = "Cancel Download", onClick = onClick)
                .clip(CircleShape)
                .background(m.bgElevated)
                .border(Marquee.outlineWidth, m.outline, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            CircularProgressIndicator(
                progress = { record.progress },
                color = m.ember,
                trackColor = m.hairline,
                modifier = Modifier.size(24.dp),
            )
        }
        else -> GlyphButton(
            Icons.Filled.Download,
            contentDescription = if (record?.status == DownloadStatus.FAILED) "Retry Download" else "Download",
            size = 52.dp,
            glyphSize = 22.dp,
            onClick = onClick,
        )
    }
}

@Composable
private fun BreadcrumbRow(
    icon: ImageVector,
    label: String,
    value: String,
    onClick: () -> Unit,
) {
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
        ) {
            Icon(icon, contentDescription = null, tint = m.ember, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Overline(label)
                Text(value, style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text, maxLines = 1)
            }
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
private fun SeasonsList(
    seasons: List<PlexSeason>,
    viewModel: DetailViewModel,
    onOpen: (PlexSeason) -> Unit,
) {
    val m = MarqueeTheme.palette
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ShelfHeader(title = "Seasons")
        Column(
            Modifier.padding(horizontal = 24.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            seasons.forEach { season ->
                val interaction = remember { MutableInteractionSource() }
                MarqueeChrome(
                    shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
                    fill = m.bgElevated,
                    stroke = m.hairline,
                    modifier = Modifier
                        .fillMaxWidth()
                        .pressable(interaction)
                        .clickable(interaction, indication = null) { onOpen(season) },
                ) {
                    Row(
                        Modifier.fillMaxWidth().padding(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AsyncImage(
                            model = viewModel.imageURL(season.thumbPath, 160, 112),
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier
                                .size(width = 80.dp, height = 56.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(m.bgSunken),
                        )
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(season.title, style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text)
                            season.leafCount?.let {
                                Text("$it episodes", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                            }
                            season.unwatchedCount?.takeIf { it > 0 }?.let {
                                Text("$it unwatched", style = MarqueeType.ui(12.sp, FontWeight.Medium), color = m.ember)
                            }
                        }
                        Icon(
                            Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                            contentDescription = null,
                            tint = m.textTertiary,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun MetadataSection(
    item: PlexHubItem,
    meta: PlexFullMetadata?,
    imageURL: (String?) -> String?,
) {
    val m = MarqueeTheme.palette
    // Prefer full metadata; fall back to whatever the hub item carries.
    val genres = meta?.genres?.takeIf { it.isNotEmpty() } ?: when (item) {
        is PlexHubItem.Movie -> item.movie.genres
        is PlexHubItem.Show -> item.show.genres
        is PlexHubItem.Episode -> emptyList()
    }
    val cast = meta?.cast ?: emptyList()
    val rows = buildList {
        meta?.directors?.takeIf { it.isNotEmpty() }?.let { add("Director" to it.joinToString(", ")) }
        meta?.writers?.takeIf { it.isNotEmpty() }?.let { add("Writer" to it.joinToString(", ")) }
        meta?.studio?.let { add("Studio" to it) }
        meta?.qualityLabel?.let { quality ->
            val versionCount = meta.mediaVersions.size
            add("Quality" to if (versionCount > 1) "$quality · $versionCount versions" else quality)
        }
    }
    val rating = meta?.audienceRating ?: meta?.criticRating

    Spacer(Modifier.height(24.dp))
    Column(Modifier.padding(horizontal = 24.dp)) {
        if (genres.isNotEmpty()) {
            Row(
                Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                genres.forEach { genre ->
                    Text(
                        genre,
                        style = MarqueeType.ui(13.sp, FontWeight.Medium),
                        color = m.textSecondary,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(m.bgElevated)
                            .border(Marquee.outlineWidth, m.outline, RoundedCornerShape(50))
                            .padding(horizontal = 13.dp, vertical = 7.dp),
                    )
                }
            }
            Spacer(Modifier.height(16.dp))
        }
        rows.forEach { (label, value) ->
            Row(Modifier.padding(vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                Overline(label, modifier = Modifier.width(110.dp), color = m.textTertiary)
                Text(value, style = MarqueeType.ui(14.sp), color = m.text)
            }
        }
        if (cast.isNotEmpty()) {
            Spacer(Modifier.height(16.dp))
            Overline("Cast", color = m.textTertiary)
            Spacer(Modifier.height(10.dp))
            Row(
                Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                cast.take(12).forEach { member -> CastAvatar(member, imageURL(member.thumbPath)) }
            }
        }
        if (rating != null && rating > 0) {
            Spacer(Modifier.height(16.dp))
            Row(Modifier.padding(vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                Overline("Rating", modifier = Modifier.width(110.dp), color = m.textTertiary)
                Text("%.1f / 10".format(rating), style = MarqueeType.ui(14.sp), color = m.text)
            }
        }
    }
}

@Composable
private fun CastAvatar(member: PlexCastMember, imageUrl: String?) {
    val m = MarqueeTheme.palette
    Column(Modifier.width(64.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier
                .size(56.dp)
                .clip(CircleShape)
                .background(m.bgElevated)
                .border(Marquee.outlineWidth, m.outline, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (imageUrl != null) {
                AsyncImage(
                    model = imageUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.size(56.dp),
                )
            } else {
                Text(
                    member.name.firstOrNull()?.uppercase() ?: "?",
                    style = MarqueeType.display(18.sp, FontWeight.SemiBold),
                    color = m.textSecondary,
                )
            }
        }
        Spacer(Modifier.height(6.dp))
        Text(
            member.name,
            style = MarqueeType.ui(11.sp),
            color = m.textSecondary,
            maxLines = 2,
            textAlign = TextAlign.Center,
        )
    }
}
