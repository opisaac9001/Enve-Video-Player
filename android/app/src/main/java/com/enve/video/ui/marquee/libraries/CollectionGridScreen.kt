package com.enve.video.ui.marquee.libraries

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.libraries.CollectionViewModel
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.MarqueeAdaptive
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.PosterTile
import com.enve.video.ui.openHubItem

@Composable
fun CollectionGridScreen(
    navController: NavController,
    connectionId: String,
    collectionId: String,
    title: String,
    viewModel: CollectionViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current

    LaunchedEffect(connectionId, collectionId) {
        viewModel.load(connectionId, collectionId)
    }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(Modifier.fillMaxWidth()) {
                    GlyphButton(
                        Icons.AutoMirrored.Outlined.ArrowBack,
                        contentDescription = "Back",
                        onClick = { navController.popBackStack() },
                    )
                }
                Text(title, style = MarqueeType.screenTitle, color = m.text, maxLines = 1)
            }

            when {
                state.isLoading && state.items.isEmpty() -> {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(color = m.ember)
                    }
                }
                state.errorText != null && state.items.isEmpty() -> {
                    MarqueeEmpty(
                        glyph = Icons.Outlined.WarningAmber,
                        title = "Something's off",
                        line = state.errorText ?: "",
                    )
                }
                state.items.isEmpty() -> {
                    MarqueeEmpty(
                        glyph = Icons.Outlined.VideoLibrary,
                        title = "No items",
                        line = "This collection is empty.",
                    )
                }
                else -> {
                    BoxWithConstraints(Modifier.fillMaxSize()) {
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
                            items(state.items, key = { it.id }) { item ->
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
}
