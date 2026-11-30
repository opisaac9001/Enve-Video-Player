package com.enve.video.ui.marquee.search

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.core.providers.HubItemSource
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.marquee.MarqueeAdaptive
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.readableColumn
import com.enve.video.ui.marquee.PosterTile
import com.enve.video.ui.marquee.home.PlayFromDialog
import com.enve.video.ui.openHubItem
import com.enve.video.ui.search.SearchViewModel

// Search — find. Debounced multi-source search; results as a PosterTile grid
// with type captions.
@Composable
fun SearchScreen(
    navController: NavController,
    viewModel: SearchViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current
    var pickerSources by remember { mutableStateOf<List<HubItemSource>>(emptyList()) }

    if (pickerSources.isNotEmpty()) {
        PlayFromDialog(
            sources = pickerSources,
            onPick = { navController.openHubItem(it.connectionId, it.item.ratingKey) },
            onDismiss = { pickerSources = emptyList() },
        )
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Text(
                "Search",
                style = MarqueeType.screenTitle,
                color = m.text,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp),
            )

            MarqueeChrome(
                shape = MarqueeChromeShape.Capsule,
                fill = m.bgElevated,
                stroke = m.hairline,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 24.dp)
                    .padding(bottom = 8.dp),
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 13.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Icon(
                        Icons.Outlined.Search,
                        contentDescription = null,
                        tint = m.textSecondary,
                        modifier = Modifier.size(18.dp),
                    )
                    Box(Modifier.weight(1f)) {
                        if (state.query.isEmpty()) {
                            Text(
                                "Search movies, shows, episodes…",
                                style = MarqueeType.ui(15.sp),
                                color = m.textTertiary,
                            )
                        }
                        BasicTextField(
                            value = state.query,
                            onValueChange = { viewModel.onQueryChanged(it) },
                            singleLine = true,
                            textStyle = MarqueeType.ui(15.sp).copy(color = m.text),
                            cursorBrush = SolidColor(m.ember),
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                    if (state.query.isNotEmpty()) {
                        Icon(
                            Icons.Outlined.Close,
                            contentDescription = "Clear",
                            tint = m.textSecondary,
                            modifier = Modifier
                                .size(18.dp)
                                .clickable { viewModel.onQueryChanged("") },
                        )
                    }
                }
            }

            when {
                state.isSearching -> Box(
                    Modifier.fillMaxWidth().padding(top = 60.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    CircularProgressIndicator(color = m.ember)
                }
                state.query.isBlank() -> MarqueeEmpty(
                    glyph = Icons.Outlined.VideoLibrary,
                    title = "Search your library",
                    line = "Find movies, shows, and episodes across all connected sources.",
                )
                state.results.isEmpty() -> MarqueeEmpty(
                    glyph = Icons.Outlined.Search,
                    title = "No results",
                    line = "No results for \"${state.query}\".",
                )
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
                            items(state.results, key = { it.id }) { item ->
                                Column(Modifier.width(tileWidth)) {
                                    PosterTile(
                                        title = item.title,
                                        imageUrl = viewModel.imageURL(item.id, item.thumbnailKey, 300, 450),
                                        subtitle = item.subtitle,
                                        progress = item.progressFraction?.toFloat(),
                                        isWatched = item.isWatched,
                                        width = tileWidth,
                                        shadowed = false,
                                        onClick = {
                                            val sources = viewModel.sources(item.id)
                                            if (sources.size > 1) {
                                                pickerSources = sources
                                            } else {
                                                navController.openHubItem(viewModel.provider(item.id)?.connectionId, item.ratingKey)
                                            }
                                        },
                                    )
                                    Text(
                                        when (item) {
                                            is PlexHubItem.Movie -> "Movie"
                                            is PlexHubItem.Show -> "TV Show"
                                            is PlexHubItem.Episode -> "Episode"
                                        },
                                        style = MarqueeType.ui(11.sp),
                                        color = m.textTertiary,
                                        modifier = Modifier.padding(top = 4.dp, start = 2.dp),
                                    )
                                }
                            }
                        }
                    }
                }
            }
            if (state.isSearching || state.query.isBlank() || state.results.isEmpty()) {
                Spacer(Modifier.weight(1f))
            }
        }
    }
}
