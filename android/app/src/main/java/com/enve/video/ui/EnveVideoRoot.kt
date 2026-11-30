package com.enve.video.ui

import android.net.Uri
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.ui.auth.AuthViewModel
import com.enve.video.ui.home.HomeViewModel
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.marquee.LocalPlayerCurtain
import com.enve.video.ui.marquee.MarqueeBar
import com.enve.video.ui.marquee.MarqueeFormat
import com.enve.video.ui.marquee.NowShowing
import com.enve.video.ui.marquee.PlayerCurtain
import com.enve.video.ui.marquee.Scrim
import com.enve.video.ui.marquee.rememberPlayerCurtain
import com.enve.video.ui.marquee.downloads.DownloadsScreen
import com.enve.video.ui.files.FilePlayerScreen
import com.enve.video.ui.marquee.files.FolderBrowserScreen
import com.enve.video.ui.marquee.detail.MediaDetailScreen
import com.enve.video.ui.marquee.detail.SeasonDetailScreen
import com.enve.video.ui.marquee.home.HomeScreen
import com.enve.video.ui.marquee.libraries.CollectionGridScreen
import com.enve.video.ui.marquee.libraries.LibrariesScreen
import com.enve.video.ui.marquee.libraries.LibraryGridScreen
import com.enve.video.ui.marquee.search.SearchScreen
import com.enve.video.ui.player.VideoPlayerScreen
import com.enve.video.ui.marquee.settings.AboutScreen
import com.enve.video.ui.marquee.settings.AppearanceSettingsScreen
import com.enve.video.ui.marquee.settings.PlaybackSettingsScreen
import com.enve.video.ui.marquee.settings.PlexManagementScreen
import com.enve.video.ui.marquee.settings.SettingsScreen
import com.enve.video.ui.marquee.settings.ShareAccessScreen
import com.enve.video.ui.marquee.settings.SiloAdminScreen
import com.enve.video.ui.marquee.settings.SourcesHubScreen
import com.enve.video.ui.marquee.settings.TipJarScreen
import com.enve.video.ui.marquee.settings.UserSwitcherScreen
import com.enve.video.ui.marquee.settings.VisibleLibrariesScreen
import com.enve.video.ui.marquee.sources.AddSourceScreen
import com.enve.video.core.widgets.VideoWidgetTarget

// Route helpers shared by every screen that opens an item/library.
object MediaRoutes {
    fun item(connectionId: String, ratingKey: String) = "media/$connectionId/$ratingKey"
    fun season(connectionId: String, ratingKey: String, title: String) =
        "season/$connectionId/$ratingKey?title=${Uri.encode(title)}"
    fun library(connectionId: String, libraryId: String, kind: PlexLibraryKind, title: String) =
        "library/$connectionId/$libraryId/${kind.name}?title=${Uri.encode(title)}"
    fun collection(connectionId: String, collectionId: String, title: String) =
        "collection/$connectionId/${Uri.encode(collectionId)}?title=${Uri.encode(title)}"
    fun player(connectionId: String, ratingKey: String, title: String, versionId: String? = null) =
        "player/$connectionId/$ratingKey?title=${Uri.encode(title)}" +
            (versionId?.let { "&version=${Uri.encode(it)}" } ?: "")
}

@Composable
fun EnveVideoRoot(authViewModel: AuthViewModel, widgetTarget: VideoWidgetTarget? = null, consumeWidgetTarget: () -> Unit = {}) {
    val navController = rememberNavController()
    val backStackEntry by navController.currentBackStackEntryAsState()
    val currentRoute = backStackEntry?.destination?.route
    val density = LocalDensity.current
    var barInset by remember { mutableStateOf(0.dp) }
    val curtain = rememberPlayerCurtain(navController)

    androidx.compose.runtime.LaunchedEffect(widgetTarget) {
        val target = widgetTarget ?: return@LaunchedEffect
        navController.navigate(MediaRoutes.player(target.connectionId, target.ratingKey, target.title))
        consumeWidgetTarget()
    }

    Box(Modifier.fillMaxSize()) {
        CompositionLocalProvider(
            LocalBottomBarInset provides barInset,
            LocalPlayerCurtain provides curtain::launch,
        ) {
            NavHost(
                navController = navController,
                startDestination = "home",
                modifier = Modifier.fillMaxSize(),
            ) {
                composable("home") { HomeScreen(navController = navController) }
                composable("libraries") { LibrariesScreen(navController = navController) }
                composable("search") { SearchScreen(navController = navController) }
                composable("folder/{connectionId}") { entry ->
                    FolderBrowserScreen(navController = navController, connectionId = entry.arguments?.getString("connectionId") ?: "")
                }
                composable("fileplayer/{url}") { entry ->
                    val enc = entry.arguments?.getString("url") ?: ""
                    val url = runCatching {
                        String(android.util.Base64.decode(enc, android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP))
                    }.getOrDefault("")
                    FilePlayerScreen(navController = navController, url = url)
                }
                composable("downloads") { DownloadsScreen(navController = navController) }
                composable("settings") {
                    SettingsScreen(
                        onBack = { navController.popBackStack() },
                        onSources = { navController.navigate("settings/sources") },
                        onPlayback = { navController.navigate("settings/playback") },
                        onAppearance = { navController.navigate("settings/appearance") },
                        onAbout = { navController.navigate("about") },
                        onTipJar = { navController.navigate("tipjar") },
                    )
                }
                composable("settings/sources") {
                    SourcesHubScreen(
                        authViewModel = authViewModel,
                        onBack = { navController.popBackStack() },
                        onConnectForm = { type -> navController.navigate("connect/${type.name}") },
                        onPlexManagement = { navController.navigate("settings/plex") },
                        onSiloAdmin = { navController.navigate("settings/silo") },
                        onVisibleLibraries = { navController.navigate("settings/libraries") },
                    )
                }
                composable("settings/libraries") { VisibleLibrariesScreen(onBack = { navController.popBackStack() }) }
                composable("settings/plex") {
                    PlexManagementScreen(
                        authViewModel = authViewModel,
                        onBack = { navController.popBackStack() },
                        onSwitchUser = { navController.navigate("users") },
                        onShareAccess = { navController.navigate("share") },
                    )
                }
                composable("settings/silo") { SiloAdminScreen(onBack = { navController.popBackStack() }) }
                composable("settings/playback") { PlaybackSettingsScreen(onBack = { navController.popBackStack() }) }
                composable("settings/appearance") { AppearanceSettingsScreen(onBack = { navController.popBackStack() }) }
                composable("about") { AboutScreen(onBack = { navController.popBackStack() }) }
                composable("tipjar") { TipJarScreen(onBack = { navController.popBackStack() }) }
                composable("share") { ShareAccessScreen(navController = navController) }
                composable("connect/{type}") { entry ->
                    val type = entry.arguments?.getString("type")
                        ?.let { runCatching { com.enve.video.core.model.ConnectionType.valueOf(it) }.getOrNull() }
                    AddSourceScreen(navController = navController, prefilledType = type)
                }
                composable("users") { UserSwitcherScreen(navController = navController) }

                composable("library/{connectionId}/{libraryId}/{kind}?title={title}") { entry ->
                    LibraryGridScreen(
                        navController = navController,
                        connectionId = entry.arguments?.getString("connectionId") ?: "",
                        libraryId = entry.arguments?.getString("libraryId") ?: "",
                        kind = entry.arguments?.getString("kind")
                            ?.let { runCatching { PlexLibraryKind.valueOf(it) }.getOrNull() }
                            ?: PlexLibraryKind.MOVIE,
                        title = entry.arguments?.getString("title") ?: "Library",
                    )
                }
                composable("collection/{connectionId}/{collectionId}?title={title}") { entry ->
                    CollectionGridScreen(
                        navController = navController,
                        connectionId = entry.arguments?.getString("connectionId") ?: "",
                        collectionId = entry.arguments?.getString("collectionId") ?: "",
                        title = entry.arguments?.getString("title") ?: "Collection",
                    )
                }
                composable("media/{connectionId}/{ratingKey}") { entry ->
                    MediaDetailScreen(
                        navController = navController,
                        connectionId = entry.arguments?.getString("connectionId") ?: "",
                        ratingKey = entry.arguments?.getString("ratingKey") ?: "",
                    )
                }
                composable("season/{connectionId}/{ratingKey}?title={title}") { entry ->
                    SeasonDetailScreen(
                        navController = navController,
                        connectionId = entry.arguments?.getString("connectionId") ?: "",
                        ratingKey = entry.arguments?.getString("ratingKey") ?: "",
                        title = entry.arguments?.getString("title") ?: "Season",
                    )
                }
                composable("player/{connectionId}/{ratingKey}?title={title}&version={version}", arguments = listOf(
                    androidx.navigation.navArgument("version") { nullable = true; defaultValue = null },
                )) { entry ->
                    VideoPlayerScreen(
                        navController = navController,
                        connectionId = entry.arguments?.getString("connectionId") ?: "",
                        ratingKey = entry.arguments?.getString("ratingKey") ?: "",
                        title = entry.arguments?.getString("title") ?: "",
                        initialVersionId = entry.arguments?.getString("version"),
                    )
                }
            }
        }

        // The curtain dim sits above content but below the dock (matching iOS,
        // where the dock stays lit for the beat before the player presents).
        curtain.Scrim()

        // Players are fully immersive — no tab bar over the controls.
        val hideTabBar = currentRoute?.startsWith("player/") == true || currentRoute?.startsWith("fileplayer/") == true
        if (!hideTabBar) MarqueeBar(
            currentRoute = currentRoute,
            nowShowing = nowShowing(navController, curtain),
            onTabSelected = { tab ->
                // Always land on the tab's root: pop any pushed detail pages back
                // to the start destination, then show the tab. saveState/restoreState
                // are intentionally omitted — with this flat graph they would re-save
                // and immediately restore a detail page pushed under the current tab,
                // making that tab's icon a no-op.
                navController.navigate(tab.route) {
                    popUpTo(navController.graph.startDestinationId) { inclusive = false }
                    launchSingleTop = true
                }
            },
            onHomeLongPress = { navController.navigate("settings/plex") },
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .onSizeChanged { barInset = with(density) { it.height.toDp() } },
        )
    }
}

// The dock's now-showing pill, sourced from the shared HomeViewModel (scoped to
// the "home" back-stack entry, the same instance HomeScreen drives) so it needs
// no ViewModel change. iOS parity with MarqueeBar reading HomeViewModel.shared.onDeck.
@Composable
private fun nowShowing(navController: NavController, curtain: PlayerCurtain): NowShowing? {
    val homeEntry = runCatching { navController.getBackStackEntry("home") }.getOrNull() ?: return null
    val homeVm: HomeViewModel = hiltViewModel(homeEntry)
    val state by homeVm.state.collectAsStateWithLifecycle()
    val item = homeVm.filtered(state.onDeck, state.selectedProviderId).firstOrNull() ?: return null
    val provider = homeVm.provider(item.id) ?: return null
    var pickerSources by remember { mutableStateOf<List<com.enve.video.core.providers.HubItemSource>>(emptyList()) }
    if (pickerSources.isNotEmpty()) {
        com.enve.video.ui.marquee.home.PlayFromDialog(
            sources = pickerSources,
            onPick = { source ->
                if (source.item is PlexHubItem.Show) navController.openHubItem(source.connectionId, source.item.ratingKey)
                else curtain.launch(MediaRoutes.player(source.connectionId, source.item.ratingKey, source.item.title))
            },
            onDismiss = { pickerSources = emptyList() },
        )
    }
    return NowShowing(
        id = item.id,
        title = item.title,
        caption = pillCaption(item),
        artworkUrl = homeVm.imageURL(item.id, item.wideArtKey, 200, 112),
        progress = item.progressFraction?.toFloat() ?: 0f,
        onTap = {
            val sources = homeVm.sources(item.id)
            if (sources.size > 1) pickerSources = sources
            else when (item) {
                is PlexHubItem.Movie, is PlexHubItem.Episode ->
                    curtain.launch(MediaRoutes.player(provider.connectionId, item.ratingKey, item.title))
                is PlexHubItem.Show ->
                    navController.navigate(MediaRoutes.item(provider.connectionId, item.ratingKey))
            }
        },
    )
}

private fun pillCaption(item: PlexHubItem): String {
    val remainingSeconds = when (item) {
        is PlexHubItem.Movie -> remainingSeconds(item.movie.viewOffsetMillis, item.movie.durationMillis)
        is PlexHubItem.Episode -> remainingSeconds(item.episode.viewOffsetMillis, item.episode.durationMillis)
        is PlexHubItem.Show -> null
    }
    return remainingSeconds?.let { MarqueeFormat.remaining(it) } ?: (item.subtitle ?: "Continue watching")
}

private fun remainingSeconds(offsetMillis: Int?, durationMillis: Int?): Long? {
    if (offsetMillis == null || durationMillis == null || durationMillis <= offsetMillis) return null
    return (durationMillis - offsetMillis) / 1000L
}

fun NavController.openHubItem(connectionId: String?, ratingKey: String) {
    if (connectionId == null) return
    navigate(MediaRoutes.item(connectionId, ratingKey))
}
