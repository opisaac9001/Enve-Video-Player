package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Storage
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp

// Top-level Settings hub — pushed from the Home/Libraries/Downloads header gear
// (no longer a dock tab). Grouped Marquee cards with navigation rows.
@Composable
fun SettingsScreen(
    onBack: () -> Unit,
    onSources: () -> Unit,
    onPlayback: () -> Unit,
    onAppearance: () -> Unit,
    onAbout: () -> Unit,
    onTipJar: () -> Unit,
) {
    SettingsSubScreen(title = "Settings", onBack = onBack) {
        SettingsHero("Settings", "Customize your sources, playback, and app experience.")
        Spacer(Modifier.height(4.dp))

        SettingsCard {
            SettingsSectionHeader("Sources & Servers", "Media servers, cloud storage, and local files")
            SettingsNavigationRow(
                title = "Sources & Servers",
                subtitle = "Connect sources and manage each platform",
                icon = Icons.Filled.Storage,
                onClick = onSources,
            )
        }

        SettingsCard {
            SettingsSectionHeader("Playback & Experience", "Quality and appearance")
            SettingsNavigationRow(
                title = "Playback",
                subtitle = "Default streaming quality",
                icon = Icons.Filled.PlayCircle,
                onClick = onPlayback,
            )
            SettingsRowDivider()
            SettingsNavigationRow(
                title = "Appearance",
                subtitle = "Theme and accent color",
                icon = Icons.Filled.Palette,
                onClick = onAppearance,
            )
        }

        SettingsCard {
            SettingsSectionHeader("About", "Version, links, and support")
            SettingsNavigationRow(
                title = "About",
                subtitle = "App version and details",
                icon = Icons.Filled.Info,
                iconColor = Color(0xFF3B82F6),
                onClick = onAbout,
            )
            SettingsRowDivider()
            SettingsNavigationRow(
                title = "Tip Jar",
                subtitle = "Support development (100% optional)",
                icon = Icons.Filled.Favorite,
                iconColor = Color(0xFFEC4899),
                onClick = onTipJar,
            )
        }
        Spacer(Modifier.height(16.dp))
    }
}
