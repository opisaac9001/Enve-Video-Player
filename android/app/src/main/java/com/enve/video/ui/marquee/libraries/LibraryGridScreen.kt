package com.enve.video.ui.marquee.libraries

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Sort
import androidx.compose.material.icons.outlined.AutoFixHigh
import androidx.compose.material.icons.outlined.FilterAlt
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.providers.plex.PlexLibrarySort
import com.enve.video.providers.plex.PlexSortDirection
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.libraries.DecadeFilter
import com.enve.video.ui.libraries.LibraryQuickFilter
import com.enve.video.ui.libraries.LibraryViewModel
import com.enve.video.ui.libraries.WatchedFilter
import com.enve.video.ui.marquee.home.MarqueeShelf
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.MarqueeAdaptive
import com.enve.video.ui.marquee.MarqueeChip
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.readableColumn
import com.enve.video.ui.marquee.PosterTile
import com.enve.video.ui.openHubItem

@Composable
fun LibraryGridScreen(
    navController: NavController,
    connectionId: String,
    libraryId: String,
    kind: PlexLibraryKind,
    title: String,
    viewModel: LibraryViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current
    val scanMessage by viewModel.scanMessage.collectAsStateWithLifecycle()
    val context = LocalContext.current
    var showSortMenu by remember { mutableStateOf(false) }
    var confirmAutomaticMetadata by remember { mutableStateOf(false) }

    LaunchedEffect(connectionId, libraryId) {
        viewModel.load(connectionId, libraryId, kind, title)
    }

    LaunchedEffect(scanMessage) {
        scanMessage?.let {
            android.widget.Toast.makeText(context, it, android.widget.Toast.LENGTH_SHORT).show()
            viewModel.clearScanMessage()
        }
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    GlyphButton(
                        Icons.AutoMirrored.Outlined.ArrowBack,
                        contentDescription = "Back",
                        onClick = { navController.popBackStack() },
                    )
                    Spacer(Modifier.weight(1f))
                    if (viewModel.supportsServerScan) {
                        GlyphButton(
                            Icons.Outlined.Refresh,
                            contentDescription = "Scan library on server",
                            onClick = { viewModel.scanLibrary() },
                        )
                    }
                    if (viewModel.supportsAutomaticMetadataMatching && state.metadataMatchProgress == null) {
                        GlyphButton(
                            Icons.Outlined.AutoFixHigh,
                            contentDescription = "Match missing metadata automatically",
                            onClick = { confirmAutomaticMetadata = true },
                        )
                    }
                    Box {
                        GlyphButton(
                            Icons.AutoMirrored.Outlined.Sort,
                            contentDescription = "Sort",
                            onClick = { showSortMenu = true },
                        )
                        DropdownMenu(expanded = showSortMenu, onDismissRequest = { showSortMenu = false }) {
                            PlexLibrarySort.available(kind).forEach { sort ->
                                DropdownMenuItem(
                                    text = {
                                        val arrow = if (state.sort == sort) {
                                            if (state.direction == PlexSortDirection.ASCENDING) " ↑" else " ↓"
                                        } else ""
                                        Text(sort.displayName + arrow)
                                    },
                                    onClick = {
                                        showSortMenu = false
                                        viewModel.setSort(sort)
                                    },
                                )
                            }
                        }
                    }
                }
                Text(title, style = MarqueeType.screenTitle, color = m.text, maxLines = 1)
                state.metadataMatchProgress?.let { progress ->
                    Text(
                        "Matching metadata ${progress.completed} of ${progress.total} · ${progress.matched} found",
                        style = MarqueeType.ui(14.sp),
                        color = m.textSecondary,
                    )
                }
            }

            LibraryFilterBar(viewModel = viewModel, kind = kind)

            when {
                state.isLoading && state.items.isEmpty() && state.continueWatching.isEmpty() -> {
                    Column(
                        Modifier.fillMaxSize(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        CircularProgressIndicator(color = m.ember)
                        state.catalogProgress?.let { progress ->
                            Spacer(Modifier.height(12.dp))
                            Text(
                                "Scanning ${progress.scannedFolders} folder${if (progress.scannedFolders == 1) "" else "s"} · " +
                                    "${progress.discoveredItems} video${if (progress.discoveredItems == 1) "" else "s"} found",
                                style = MarqueeType.ui(14.sp),
                                color = m.textSecondary,
                            )
                        }
                    }
                }
                state.errorText != null && state.items.isEmpty() && state.continueWatching.isEmpty() -> {
                    MarqueeEmpty(
                        glyph = Icons.Outlined.WarningAmber,
                        title = "Something's off",
                        line = state.errorText ?: "",
                    )
                }
                state.filteredItems.isEmpty() && state.items.isNotEmpty() && state.continueWatching.isEmpty() -> {
                    MarqueeEmpty(
                        glyph = Icons.Outlined.FilterAlt,
                        title = "No items match these filters",
                    )
                }
                else -> {
                    BoxWithConstraints(Modifier.fillMaxSize().readableColumn()) {
                        val columns = MarqueeAdaptive.posterColumnCount(maxWidth)
                        val tileWidth = MarqueeAdaptive.posterTileWidth(maxWidth, columns)
                        val hPadding = MarqueeAdaptive.horizontalPadding(maxWidth)
                        LazyVerticalGrid(
                            columns = GridCells.Fixed(columns),
                            horizontalArrangement = Arrangement.spacedBy(MarqueeAdaptive.gridSpacing(maxWidth)),
                            verticalArrangement = Arrangement.spacedBy(16.dp),
                            contentPadding = PaddingValues(
                                start = hPadding, end = hPadding, top = 8.dp,
                                bottom = bottomInset + 16.dp,
                            ),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            if (state.continueWatching.isNotEmpty()) {
                                item(span = { GridItemSpan(maxLineSpan) }) {
                                    Box(Modifier.width(maxWidth).offset(x = -hPadding)) {
                                        MarqueeShelf(
                                            title = "Continue Watching",
                                            items = state.continueWatching,
                                            wide = true,
                                            imageURL = { viewModel.imageURL(it.wideArtKey, 400, 225) },
                                            onSelect = { navController.openHubItem(connectionId, it.ratingKey) },
                                            onToggleWatched = { viewModel.toggleWatched(it) },
                                        )
                                    }
                                }
                            }
                            items(state.filteredItems, key = { it.id }) { item ->
                                PosterTile(
                                    title = item.title,
                                    imageUrl = viewModel.imageURL(item.thumbnailKey),
                                    subtitle = item.subtitle,
                                    progress = item.progressFraction?.toFloat(),
                                    isWatched = item.isWatched,
                                    width = tileWidth,
                                    shadowed = false,
                                    onClick = { navController.openHubItem(connectionId, item.ratingKey) },
                                    onToggleWatched = { viewModel.toggleWatched(item) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    if (confirmAutomaticMetadata) {
        AlertDialog(
            onDismissRequest = { confirmAutomaticMetadata = false },
            title = { Text("Match missing metadata?") },
            text = {
                Text(
                    "Enve will apply the best search result to every unmatched file in this library. " +
                        "Existing matches stay unchanged, and incorrect results can still be fixed from each item’s detail page.",
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmAutomaticMetadata = false
                        viewModel.applyBestMetadataMatches()
                    },
                ) {
                    Text("Match all", color = m.ember)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmAutomaticMetadata = false }) {
                    Text("Cancel")
                }
            },
        )
    }
}

// Watched and decade filters are local; changing the first genre reloads the server results.
@Composable
private fun LibraryFilterBar(viewModel: LibraryViewModel, kind: PlexLibraryKind) {
    val state by viewModel.state.collectAsStateWithLifecycle()

    Column {
        Row(
            Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            LibraryQuickFilter.entries.forEach { filter ->
                MarqueeChip(
                    title = filter.displayName(kind),
                    isSelected = state.quickFilter == filter,
                    onClick = { viewModel.setQuickFilter(filter, kind) },
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Row(
            Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            WatchedFilter.entries.forEach { filter ->
                MarqueeChip(
                    title = filter.displayName,
                    isSelected = state.watchedFilter == filter,
                    onClick = { viewModel.setWatchedFilter(filter) },
                )
            }
            Spacer(Modifier.width(4.dp))
            DecadeFilter.entries.forEach { filter ->
                MarqueeChip(
                    title = filter.displayName,
                    isSelected = state.decadeFilter == filter,
                    onClick = { viewModel.setDecadeFilter(filter) },
                )
            }
        }
        if (state.genres.isNotEmpty()) {
            Spacer(Modifier.height(8.dp))
            Row(
                Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 24.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                MarqueeChip(
                    title = "All",
                    isSelected = state.selectedGenres.isEmpty(),
                    onClick = { viewModel.toggleGenre(null) },
                )
                state.genres.forEach { genre ->
                    MarqueeChip(
                        title = genre.title,
                        isSelected = genre.key in state.selectedGenres,
                        onClick = { viewModel.toggleGenre(genre) },
                    )
                }
            }
        }
        Spacer(Modifier.height(10.dp))
    }
}
