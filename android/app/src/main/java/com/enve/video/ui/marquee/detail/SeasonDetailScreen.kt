package com.enve.video.ui.marquee.detail

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.MoreVert
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.ui.MediaRoutes
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.detail.DetailViewModel
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType

// One season as an EpisodeRow list; tapping an episode opens its detail (iOS
// EpisodeDetailScreen), where Play/Resume lives. The ⋯ menu holds the bulk
// watched/unwatched actions.
@Composable
fun SeasonDetailScreen(
    navController: NavController,
    connectionId: String,
    ratingKey: String,
    title: String,
    viewModel: DetailViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val bottomInset = LocalBottomBarInset.current

    LaunchedEffect(connectionId, ratingKey) { viewModel.loadSeason(connectionId, ratingKey) }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    GlyphButton(
                        Icons.AutoMirrored.Outlined.ArrowBack,
                        contentDescription = "Back",
                        onClick = { navController.popBackStack() },
                    )
                    Spacer(Modifier.weight(1f))
                    var menu by remember { mutableStateOf(false) }
                    Box {
                        GlyphButton(
                            Icons.Outlined.MoreVert,
                            contentDescription = "More",
                            onClick = { menu = true },
                        )
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(
                                text = { Text("Mark Season Watched") },
                                onClick = { menu = false; viewModel.markSeasonWatched(connectionId, true) },
                            )
                            DropdownMenuItem(
                                text = { Text("Mark Season Unwatched") },
                                onClick = { menu = false; viewModel.markSeasonWatched(connectionId, false) },
                            )
                        }
                    }
                }
                Text(title, style = MarqueeType.screenTitle, color = m.text, maxLines = 1)
            }

            if (state.isLoading) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = m.ember)
                }
            } else {
                LazyColumn(
                    contentPadding = PaddingValues(start = 24.dp, end = 24.dp, top = 4.dp, bottom = bottomInset + 16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    items(state.episodes.size, key = { state.episodes[it].id }) { index ->
                        val ep = state.episodes[index]
                        EpisodeRow(
                            episode = ep,
                            imageUrl = viewModel.imageURL(ep.thumbPath, 200, 112),
                            onToggleWatched = { viewModel.toggleWatched(connectionId, ep.ratingKey, ep.isWatched) },
                        ) {
                            navController.navigate(MediaRoutes.item(connectionId, ep.ratingKey))
                        }
                    }
                }
            }
        }
    }
}
