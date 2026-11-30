package com.enve.video.ui.marquee.home

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material.icons.outlined.WarningAmber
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
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.R
import com.enve.video.core.providers.HubItemSource
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.ui.MediaRoutes
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.home.HomeViewModel
import com.enve.video.ui.marquee.AmbientColorStore
import com.enve.video.ui.marquee.BackdropHero
import com.enve.video.ui.marquee.BackdropTile
import com.enve.video.ui.marquee.EmberButton
import com.enve.video.ui.marquee.Filmstrip
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.LocalLowMotion
import com.enve.video.ui.marquee.LocalPlayerCurtain
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChip
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.PosterTile
import com.enve.video.ui.marquee.ScreenGlow
import com.enve.video.ui.marquee.settings.PlexProfileQuickAction
import com.enve.video.ui.marquee.readableColumn
import com.enve.video.ui.marquee.ShelfHeader
import com.enve.video.ui.marquee.ShelfLedge
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.openHubItem
import java.util.Calendar
import java.util.Locale
import kotlinx.coroutines.launch

// Home — "tonight". A backdrop-led hero carousel for the top continue-watching
// items, then shelves.
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    navController: NavController,
    homeViewModel: HomeViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by homeViewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val lowMotion = LocalLowMotion.current
    val launchPlayer = LocalPlayerCurtain.current
    var isRefreshing by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { homeViewModel.load() }

    val sel = state.selectedProviderId
    val onDeck = remember(state.onDeck, sel) { homeViewModel.filtered(state.onDeck, sel) }
    val recentlyAdded = remember(state.recentlyAdded, sel) { homeViewModel.filtered(state.recentlyAdded, sel) }
    val libraries = remember(state.libraries, sel) {
        homeViewModel.filteredLibraries(state.libraries, sel)
    }
    val heroItems = remember(onDeck) { onDeck.take(3) }
    val shelfDeck = remember(onDeck) { onDeck.drop(onDeck.take(3).size) }

    val heroAmbients = remember { mutableStateMapOf<String, Color>() }
    LaunchedEffect(heroItems.map { it.id }, m.ember) {
        heroItems.forEach { item ->
            val url = homeViewModel.imageURL(item.id, item.wideArtKey, 400, 225)
            heroAmbients[item.id] = AmbientColorStore.resolve(context, item.id, url, m.ember)
        }
    }

    val pagerState = rememberPagerState(pageCount = { heroItems.size })
    val currentHero = heroItems.getOrNull(pagerState.currentPage) ?: heroItems.firstOrNull()
    val glowTint by animateColorAsState(
        currentHero?.let { heroAmbients[it.id] } ?: m.ember,
        if (lowMotion) snap() else tween(500),
        label = "glowTint",
    )

    var pickerSources by remember { mutableStateOf<List<HubItemSource>>(emptyList()) }
    val openItem: (PlexHubItem) -> Unit = { item ->
        val sources = homeViewModel.sources(item.id)
        if (sources.size > 1) {
            pickerSources = sources
        } else {
            navController.openHubItem(homeViewModel.provider(item.id)?.connectionId, item.ratingKey)
        }
    }

    if (pickerSources.isNotEmpty()) {
        PlayFromDialog(
            sources = pickerSources,
            onPick = { navController.openHubItem(it.connectionId, it.item.ratingKey) },
            onDismiss = { pickerSources = emptyList() },
        )
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        if (heroItems.isNotEmpty()) {
            ScreenGlow(
                tint = glowTint,
                breathe = false,
                intensity = 0.55f,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(500.dp)
                    .offset(y = (-120).dp),
            )
        }
        PullToRefreshBox(
            isRefreshing = isRefreshing,
            onRefresh = {
                scope.launch {
                    isRefreshing = true
                    homeViewModel.load()
                    isRefreshing = false
                }
            },
            modifier = Modifier.fillMaxSize(),
        ) {
            Column(
                Modifier
                    .fillMaxHeight()
                    .readableColumn()
                    .statusBarsPadding()
                    .verticalScroll(rememberScrollState())
                    .padding(top = 8.dp, bottom = bottomInset + 16.dp),
                verticalArrangement = Arrangement.spacedBy(28.dp),
            ) {
                HomeHeader(
                    onSettings = { navController.navigate("settings") },
                )

                when {
                    state.isLoading && state.onDeck.isEmpty() && state.recentlyAdded.isEmpty() -> {
                        Box(Modifier.fillMaxWidth().padding(top = 120.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(color = m.ember)
                        }
                    }
                    state.errorText != null && state.onDeck.isEmpty() -> {
                        val message = state.errorText ?: ""
                        val noSource = message.contains("No source", ignoreCase = true)
                        val retry: () -> Unit = { scope.launch { homeViewModel.load() } }
                        MarqueeEmpty(
                            glyph = Icons.Outlined.WarningAmber,
                            title = "Nothing showing",
                            line = message,
                            actionTitle = if (noSource) "Add Source" else "Retry",
                            action = if (noSource) {
                                { navController.navigate("settings/sources") }
                            } else {
                                retry
                            },
                            secondaryActionTitle = if (noSource) "Retry" else null,
                            secondaryAction = if (noSource) retry else null,
                        )
                    }
                    else -> {
                        if (state.filterProviders.isNotEmpty()) {
                            SourceFilterChips(
                                providers = state.filterProviders,
                                selectedId = sel,
                                onSelect = { homeViewModel.setProviderFilter(it) },
                            )
                        }
                        if (heroItems.isNotEmpty()) {
                            if (heroItems.size == 1) {
                                HeroCard(
                                    item = heroItems[0],
                                    ambient = heroAmbients[heroItems[0].id],
                                    imageUrl = homeViewModel.imageURL(heroItems[0].id, heroItems[0].wideArtKey, 1200, 675),
                                    onOpen = { openItem(heroItems[0]) },
                                    onPlay = { heroPlay(heroItems[0], launchPlayer, homeViewModel, openItem) },
                                )
                            } else {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    HorizontalPager(state = pagerState) { page ->
                                        val item = heroItems[page]
                                        HeroCard(
                                            item = item,
                                            ambient = heroAmbients[item.id],
                                            imageUrl = homeViewModel.imageURL(item.id, item.wideArtKey, 1200, 675),
                                            onOpen = { openItem(item) },
                                            onPlay = { heroPlay(item, launchPlayer, homeViewModel, openItem) },
                                        )
                                    }
                                    HeroPageDots(
                                        count = heroItems.size,
                                        current = pagerState.currentPage,
                                        activeTint = currentHero?.let { heroAmbients[it.id] } ?: m.ember,
                                    )
                                }
                            }
                        }
                        if (shelfDeck.isNotEmpty()) {
                            MarqueeShelf(
                                title = "Continue Watching",
                                items = shelfDeck,
                                wide = true,
                                imageURL = { homeViewModel.imageURL(it.id, it.wideArtKey, 400, 225) },
                                onSelect = openItem,
                                onToggleWatched = { homeViewModel.toggleWatched(it) },
                            )
                        }
                        if (recentlyAdded.isNotEmpty()) {
                            MarqueeShelf(
                                title = "New on the Shelf",
                                items = recentlyAdded,
                                wide = false,
                                imageURL = { homeViewModel.imageURL(it.id, it.thumbnailKey, 300, 450) },
                                onSelect = openItem,
                                onToggleWatched = { homeViewModel.toggleWatched(it) },
                            )
                        }
                        if (libraries.isNotEmpty()) {
                            LibraryShortcuts(
                                libraries = libraries,
                                onOpen = { lib ->
                                    val provider = homeViewModel.libraryProvider(lib.sourceKey)
                                    if (lib.kind.isVideo && provider != null) {
                                        navController.navigate(
                                            MediaRoutes.library(provider.connectionId, lib.id, lib.kind, lib.title),
                                        )
                                    }
                                },
                            )
                        }
                    }
                }
            }
        }
    }
}

// Hero Resume plays movies/episodes directly (the player auto-resumes from the
// server offset, same as detail's Resume); shows and multi-source titles go
// through openItem (detail / "Play from"). Launches through the curtain so the
// room dims before the player presents.
private fun heroPlay(
    item: PlexHubItem,
    launchPlayer: (String) -> Unit,
    homeViewModel: HomeViewModel,
    openItem: (PlexHubItem) -> Unit,
) {
    if (homeViewModel.sources(item.id).size > 1) return openItem(item)
    when (item) {
        is PlexHubItem.Movie, is PlexHubItem.Episode -> {
            val provider = homeViewModel.provider(item.id) ?: return
            launchPlayer(MediaRoutes.player(provider.connectionId, item.ratingKey, item.title))
        }
        is PlexHubItem.Show -> openItem(item)
    }
}

@Composable
private fun HomeHeader(onSettings: () -> Unit) {
    val m = MarqueeTheme.palette
    val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
    val screenTitle = if (hour >= 17 || hour < 5) "Tonight" else "Today"
    val wide = LocalConfiguration.current.screenWidthDp >= 600
    val showsLogo = LocalDensity.current.fontScale < 1.5f
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(
            Modifier.weight(1f).semantics(mergeDescendants = true) { heading() },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (showsLogo) {
                Image(
                    painterResource(R.drawable.enve_video_logo),
                    contentDescription = null,
                    modifier = Modifier.size(if (wide) 56.dp else 44.dp),
                )
            }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Overline(if (wide) "Enve Collection · ${greeting()}" else "Enve Collection", maxLines = 1)
                Text(screenTitle, style = MarqueeType.screenTitle, color = m.text)
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PlexProfileQuickAction()
            GlyphButton(Icons.Outlined.Settings, contentDescription = "Settings", onClick = onSettings)
        }
    }
}

// "Sunday evening" — weekday + daypart, matching iOS MarqueeFormat.greeting().
private fun greeting(): String {
    val cal = Calendar.getInstance()
    val weekday = cal.getDisplayName(Calendar.DAY_OF_WEEK, Calendar.LONG, Locale.getDefault()) ?: ""
    val part = when (cal.get(Calendar.HOUR_OF_DAY)) {
        in 5..11 -> "morning"
        in 12..16 -> "afternoon"
        in 17..21 -> "evening"
        22, 23 -> "night"
        else -> "late night"
    }
    return "$weekday $part"
}

@Composable
private fun HeroCard(
    item: PlexHubItem,
    ambient: Color?,
    imageUrl: String?,
    onOpen: () -> Unit,
    onPlay: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val shape = RoundedCornerShape(Marquee.radiusCard)
    val interaction = remember { MutableInteractionSource() }
    Box(
        Modifier
            .padding(horizontal = 16.dp)
            .pressable(interaction)
            .clip(shape)
            .border(Marquee.outlineWidth, m.outline, shape)
            .clickable(interaction, indication = null, onClick = onOpen),
    ) {
        BackdropHero(
            title = item.title,
            imageUrl = imageUrl,
            overline = "Continue Watching",
            meta = listOfNotNull(item.subtitle),
            height = 340.dp,
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.padding(top = 6.dp),
            ) {
                val progress = item.progressFraction
                EmberButton(
                    title = if ((progress ?: 0.0) > 0.001) "Resume" else "Play",
                    icon = Icons.Filled.PlayArrow,
                    tint = ambient,
                    onClick = onPlay,
                )
                if (progress != null && progress > 0.001) {
                    Filmstrip(
                        progress = progress.toFloat(),
                        tint = ambient ?: m.ember,
                        modifier = Modifier.width(72.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun HeroPageDots(count: Int, current: Int, activeTint: Color) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().clearAndSetSemantics {},
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
    ) {
        repeat(count) { index ->
            val isCurrent = index == current
            Box(
                Modifier
                    .size(width = if (isCurrent) 18.dp else 6.dp, height = 6.dp)
                    .background(if (isCurrent) activeTint else m.textTertiary.copy(alpha = 0.45f), CircleShape),
            )
        }
    }
}

@Composable
private fun SourceFilterChips(
    providers: List<Pair<String, String>>,
    selectedId: String?,
    onSelect: (String?) -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(horizontal = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        MarqueeChip(title = "All", isSelected = selectedId == null) { onSelect(null) }
        providers.forEach { (id, name) ->
            MarqueeChip(title = name, isSelected = selectedId == id) { onSelect(id) }
        }
    }
}

// iOS "Play from" confirmation dialog for a title held by several sources.
@Composable
internal fun PlayFromDialog(
    sources: List<HubItemSource>,
    onPick: (HubItemSource) -> Unit,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Play from") },
        text = {
            Column {
                sources.forEach { source ->
                    TextButton(
                        onClick = {
                            onDismiss()
                            onPick(source)
                        },
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text(source.label, color = m.ember, modifier = Modifier.fillMaxWidth())
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text("Cancel") }
        },
    )
}

// Horizontal shelf of hub items resting on a wood ledge.
@Composable
internal fun MarqueeShelf(
    title: String,
    items: List<PlexHubItem>,
    wide: Boolean,
    imageURL: (PlexHubItem) -> String?,
    onSelect: (PlexHubItem) -> Unit,
    onToggleWatched: (PlexHubItem) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ShelfHeader(title = title)
        LazyRow(
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            contentPadding = PaddingValues(horizontal = 24.dp, vertical = 4.dp),
        ) {
            items(items.size, key = { items[it].id }) { index ->
                val item = items[index]
                if (wide) {
                    BackdropTile(
                        title = item.title,
                        imageUrl = imageURL(item),
                        subtitle = item.subtitle,
                        progress = item.progressFraction?.toFloat(),
                        isWatched = item.isWatched,
                        onClick = { onSelect(item) },
                        onToggleWatched = { onToggleWatched(item) },
                    )
                } else {
                    PosterTile(
                        title = item.title,
                        imageUrl = imageURL(item),
                        subtitle = item.subtitle,
                        progress = item.progressFraction?.toFloat(),
                        isWatched = item.isWatched,
                        onClick = { onSelect(item) },
                        onToggleWatched = { onToggleWatched(item) },
                    )
                }
            }
        }
        ShelfLedge(Modifier.padding(horizontal = 16.dp))
    }
}

@Composable
private fun LibraryShortcuts(libraries: List<PlexLibrary>, onOpen: (PlexLibrary) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ShelfHeader(title = "Libraries")
        Column(
            Modifier.padding(horizontal = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            libraries.chunked(2).forEach { row ->
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    row.forEach { lib ->
                        LibraryShortcutRow(
                            library = lib,
                            modifier = Modifier.weight(1f),
                            onClick = { onOpen(lib) },
                        )
                    }
                    if (row.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}

// One library shortcut — outlined row with an ember type badge.
@Composable
private fun LibraryShortcutRow(
    library: PlexLibrary,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    MarqueeChrome(
        shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
        fill = m.bgElevated,
        stroke = m.hairline,
        modifier = modifier
            .pressable(interaction)
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick),
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier.size(32.dp).background(m.emberSoft, RoundedCornerShape(8.dp)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = if (library.kind == PlexLibraryKind.SHOW) Icons.Outlined.Tv else Icons.Outlined.Movie,
                    contentDescription = null,
                    tint = m.ember,
                    modifier = Modifier.size(19.dp),
                )
            }
            Text(
                library.title,
                style = MarqueeType.ui(15.sp, FontWeight.Medium),
                color = m.text,
                maxLines = 1,
            )
        }
    }
}
