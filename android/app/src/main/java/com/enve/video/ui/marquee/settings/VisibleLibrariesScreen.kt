package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.MusicNote
import androidx.compose.material.icons.outlined.Photo
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.settings.VisibleLibrariesViewModel

// Per-source library toggles. Hidden libraries disappear from Home, Libraries,
// and Search; the toggle takes effect immediately via connectionsChanged.
@Composable
fun VisibleLibrariesScreen(
    onBack: () -> Unit,
    viewModel: VisibleLibrariesViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val hidden by viewModel.hiddenEntries.collectAsStateWithLifecycle()

    LaunchedEffect(Unit) { viewModel.load() }

    SettingsSubScreen(title = "Visible Libraries", onBack = onBack) {
        SettingsHero("Visible Libraries", "Choose which libraries appear in Home, Libraries, and Search.")
        Spacer(Modifier.height(8.dp))

        when {
            state.isLoading -> Box(
                Modifier.fillMaxWidth().padding(vertical = 32.dp),
                contentAlignment = Alignment.Center,
            ) {
                CircularProgressIndicator(color = m.ember)
            }
            state.sections.isEmpty() -> SettingsCard {
                Text(
                    "No libraries found. Connect a source first.",
                    style = MarqueeType.ui(13.sp),
                    color = m.textSecondary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 16.dp),
                )
            }
            else -> state.sections.forEach { section ->
                SettingsCard {
                    SettingsSectionHeader(section.connection.name)
                    section.libraries.forEachIndexed { index, library ->
                        if (index > 0) SettingsRowDivider()
                        val visible = remember(hidden, library.id) {
                            !viewModel.isHidden(section.connection.id, library.id)
                        }
                        LibraryToggleRow(library = library, checked = visible) {
                            viewModel.setHidden(!it, section.connection.id, library.id)
                        }
                    }
                }
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun LibraryToggleRow(library: PlexLibrary, checked: Boolean, onChange: (Boolean) -> Unit) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsIconTile(
            when (library.kind) {
                PlexLibraryKind.MOVIE -> Icons.Outlined.Movie
                PlexLibraryKind.SHOW -> Icons.Outlined.Tv
                PlexLibraryKind.MUSIC -> Icons.Outlined.MusicNote
                PlexLibraryKind.PHOTO -> Icons.Outlined.Photo
            },
            m.ember,
            glyphSize = 18.dp,
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(library.title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text, maxLines = 1)
            Text(
                when (library.kind) {
                    PlexLibraryKind.MOVIE -> "Movies"
                    PlexLibraryKind.SHOW -> "TV Shows"
                    PlexLibraryKind.MUSIC -> "Music"
                    PlexLibraryKind.PHOTO -> "Photos"
                },
                style = MarqueeType.ui(12.sp),
                color = m.textSecondary,
            )
        }
        Spacer(Modifier.width(8.dp))
        Switch(
            checked = checked,
            onCheckedChange = onChange,
            colors = SwitchDefaults.colors(checkedTrackColor = m.ember, checkedThumbColor = m.readableOnEmber),
        )
    }
}
