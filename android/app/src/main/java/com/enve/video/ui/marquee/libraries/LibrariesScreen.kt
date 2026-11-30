package com.enve.video.ui.marquee.libraries

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.material.icons.outlined.Done
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.MusicNote
import androidx.compose.material.icons.outlined.Photo
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.ui.MediaRoutes
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.libraries.CollectionTile
import com.enve.video.ui.libraries.LibrariesViewModel
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.marquee.readableColumn
import com.enve.video.ui.marquee.settings.PlexProfileQuickAction
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LibrariesScreen(
    navController: NavController,
    viewModel: LibrariesViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val hidden by viewModel.hiddenEntries.collectAsStateWithLifecycle()
    val scanMessage by viewModel.scanMessage.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var unsupported by remember { mutableStateOf<PlexLibrary?>(null) }
    var editing by remember { mutableStateOf(false) }
    var isRefreshing by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { viewModel.load() }

    LaunchedEffect(scanMessage) {
        scanMessage?.let {
            android.widget.Toast.makeText(context, it, android.widget.Toast.LENGTH_SHORT).show()
            viewModel.clearScanMessage()
        }
    }

    // Manage mode includes hidden libraries so users can restore them.
    val shown = remember(state.libraries, hidden, editing) {
        if (editing) state.libraries else state.libraries.filterNot { viewModel.isHidden(it) }
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("Libraries", style = MarqueeType.screenTitle, color = m.text)
                Spacer(Modifier.weight(1f))
                if (state.libraries.isNotEmpty()) {
                    if (viewModel.anyServerScan && !editing) {
                        GlyphButton(
                            Icons.Outlined.Refresh,
                            contentDescription = "Scan all libraries on server",
                            onClick = { viewModel.scanAllLibraries() },
                        )
                    }
                    GlyphButton(
                        if (editing) Icons.Outlined.Done else Icons.Outlined.Tune,
                        contentDescription = if (editing) "Done" else "Manage libraries",
                        onClick = { editing = !editing },
                    )
                }
                PlexProfileQuickAction()
                GlyphButton(
                    Icons.Outlined.Settings,
                    contentDescription = "Settings",
                    onClick = { navController.navigate("settings") },
                )
            }

            PullToRefreshBox(
                isRefreshing = isRefreshing,
                onRefresh = {
                    scope.launch {
                        isRefreshing = true
                        viewModel.load()
                        isRefreshing = false
                    }
                },
                modifier = Modifier.fillMaxSize(),
            ) {
                Column(
                    Modifier
                        .fillMaxHeight()
                        .readableColumn()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 24.dp)
                        .padding(bottom = bottomInset + 16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    when {
                        state.isLoading -> Column(
                            Modifier.fillMaxWidth().padding(top = 120.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            CircularProgressIndicator(color = m.ember)
                            if (state.catalogProgress.isNotEmpty()) {
                                val folders = state.catalogProgress.sumOf { it.scannedFolders }
                                val items = state.catalogProgress.sumOf { it.discoveredItems }
                                Text(
                                    "Scanning $folders folder${if (folders == 1) "" else "s"} · $items video${if (items == 1) "" else "s"} found",
                                    style = MarqueeType.ui(14.sp),
                                    color = m.textSecondary,
                                )
                            }
                        }
                        state.errorText != null -> MarqueeEmpty(
                            glyph = Icons.Outlined.GridView,
                            title = "No libraries",
                            line = state.errorText ?: "",
                        )
                        else -> {
                            if (!editing && state.collections.isNotEmpty()) {
                                Overline("Collections", Modifier.padding(top = 4.dp))
                                state.collections.forEach { tile ->
                                    CollectionRow(tile = tile, onClick = {
                                        navController.navigate(
                                            MediaRoutes.collection(tile.connectionId, tile.collection.id, tile.collection.title)
                                        )
                                    })
                                }
                                Overline("Libraries", Modifier.padding(top = 12.dp))
                            }
                            shown.forEach { lib ->
                                LibraryRow(
                                    library = lib,
                                    editing = editing,
                                    isHidden = viewModel.isHidden(lib),
                                    onClick = {
                                        if (editing) {
                                            viewModel.setHidden(lib, !viewModel.isHidden(lib))
                                        } else {
                                            val provider = viewModel.provider(lib.sourceKey)
                                            if (lib.kind.isVideo && provider != null) {
                                                navController.navigate(
                                                    MediaRoutes.library(provider.connectionId, lib.id, lib.kind, lib.title)
                                                )
                                            } else {
                                                unsupported = lib
                                            }
                                        }
                                    },
                                    onLongClick = { if (!editing) viewModel.scanLibrary(lib) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    unsupported?.let { lib ->
        AlertDialog(
            onDismissRequest = { unsupported = null },
            confirmButton = {
                TextButton(onClick = { unsupported = null }) { Text("Got it", color = m.ember) }
            },
            title = { Text(lib.title) },
            text = { Text("This library type isn't supported in the video player. Music and audiobooks live in the Enve Music and Book players.") },
        )
    }
}

@Composable
private fun LibraryRow(
    library: PlexLibrary,
    editing: Boolean,
    isHidden: Boolean,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    InkRow(
        glyph = when (library.kind) {
            PlexLibraryKind.MOVIE -> Icons.Outlined.Movie
            PlexLibraryKind.SHOW -> Icons.Outlined.Tv
            PlexLibraryKind.MUSIC -> Icons.Outlined.MusicNote
            PlexLibraryKind.PHOTO -> Icons.Outlined.Photo
        },
        title = library.title,
        count = library.itemCount,
        onClick = onClick,
        onLongClick = onLongClick,
        modifier = Modifier.alpha(if (editing && isHidden) 0.4f else 1f),
        trailing = if (editing) {
            {
                Icon(
                    if (isHidden) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility,
                    contentDescription = if (isHidden) "Show" else "Hide",
                    tint = if (isHidden) m.textTertiary else m.ember,
                    modifier = Modifier.size(22.dp),
                )
            }
        } else null,
    )
}

@Composable
private fun CollectionRow(tile: CollectionTile, onClick: () -> Unit) {
    InkRow(
        glyph = Icons.Outlined.VideoLibrary,
        title = tile.collection.title,
        count = tile.collection.childCount,
        onClick = onClick,
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun InkRow(
    glyph: ImageVector,
    title: String,
    count: Int?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    MarqueeChrome(
        shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
        fill = m.bgElevated,
        stroke = m.hairline,
        modifier = modifier
            .fillMaxWidth()
            .pressable(interaction)
            .combinedClickable(
                interactionSource = interaction,
                indication = null,
                onClick = onClick,
                onLongClick = onLongClick,
            ),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier.size(34.dp).background(m.emberSoft, RoundedCornerShape(9.dp)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(glyph, contentDescription = null, tint = m.ember, modifier = Modifier.size(20.dp))
            }
            Text(
                title,
                style = MarqueeType.ui(16.sp, FontWeight.Medium),
                color = m.text,
                maxLines = 1,
                modifier = Modifier.weight(1f),
            )
            if (trailing != null) {
                trailing()
            } else {
                count?.let {
                    Text("$it", style = MarqueeType.ui(12.sp), color = m.textSecondary)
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
