package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.material.icons.filled.Brush
import androidx.compose.material.icons.filled.Crop169
import androidx.compose.material.icons.filled.FormatSize
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material.icons.filled.Swipe
import androidx.compose.material.icons.filled.VideoSettings
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.SubtitleBackground
import com.enve.video.data.prefs.SubtitleColor
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.settings.SettingsViewModel

@Composable
fun PlaybackSettingsScreen(
    onBack: () -> Unit,
    settingsViewModel: SettingsViewModel = hiltViewModel(),
) {
    val quality by settingsViewModel.quality.collectAsStateWithLifecycle()
    val downloadQuality by settingsViewModel.downloadQuality.collectAsStateWithLifecycle()
    val preferredAudio by settingsViewModel.preferredAudio.collectAsStateWithLifecycle()
    val preferredSubtitle by settingsViewModel.preferredSubtitle.collectAsStateWithLifecycle()
    val allowPortrait by settingsViewModel.allowPortrait.collectAsStateWithLifecycle()
    val swipeGestures by settingsViewModel.swipeGesturesEnabled.collectAsStateWithLifecycle()
    val subScale by settingsViewModel.subtitleScale.collectAsStateWithLifecycle()
    val subColor by settingsViewModel.subtitleColor.collectAsStateWithLifecycle()
    val subBg by settingsViewModel.subtitleBackground.collectAsStateWithLifecycle()

    // No "Medium": 1.0 applies no override, which is exactly "System" (matches iOS).
    val scaleOptions = listOf("System" to 1.0f, "Small" to 0.75f, "Large" to 1.25f, "Extra Large" to 1.5f, "Huge" to 2.0f)
    val subtitleLangs = com.enve.video.data.prefs.languageOptions + ("off" to "Off")
    fun langLabel(value: String) = com.enve.video.data.prefs.languageOptions.firstOrNull { it.first == value }?.second
        ?: if (value == "off") "Off" else "Auto"

    SettingsSubScreen(title = "Playback", onBack = onBack) {
        SettingsHero("Playback", "Control streaming quality and subtitles.")
        Spacer(Modifier.height(8.dp))

        SettingsCard {
            SettingsSectionHeader("Quality", "Default streaming and download quality")
            PickerRow(Icons.Filled.VideoSettings, "Streaming Quality", quality.displayName) {
                PlaybackQuality.entries.map { it.displayName to { settingsViewModel.setQuality(it) } }
            }
            SettingsRowDivider()
            PickerRow(Icons.Filled.VideoSettings, "Download Quality", downloadQuality.displayName) {
                PlaybackQuality.entries.map { it.displayName to { settingsViewModel.setDownloadQuality(it) } }
            }
        }

        SettingsCard {
            SettingsSectionHeader("Languages", "Preferred audio and subtitle tracks for new playback")
            PickerRow(Icons.Filled.VideoSettings, "Audio Language", langLabel(preferredAudio)) {
                com.enve.video.data.prefs.languageOptions.map { (v, l) -> l to { settingsViewModel.setPreferredAudio(v) } }
            }
            SettingsRowDivider()
            PickerRow(Icons.Filled.VideoSettings, "Subtitle Language", langLabel(preferredSubtitle)) {
                subtitleLangs.map { (v, l) -> l to { settingsViewModel.setPreferredSubtitle(v) } }
            }
        }

        SettingsCard {
            SettingsSectionHeader("Player", "Behavior during playback")
            ToggleRow(
                Icons.Filled.ScreenRotation,
                "Allow Portrait During Playback",
                "By default the player locks to landscape. Turn this on to allow portrait when rotated.",
                allowPortrait,
            ) { settingsViewModel.setAllowPortrait(it) }
            SettingsRowDivider()
            ToggleRow(
                Icons.Filled.Swipe,
                "Player Swipe Gestures",
                "Swipe vertically on the right to change volume or horizontally to seek. Turn this off to avoid accidental changes.",
                swipeGestures,
            ) { settingsViewModel.setSwipeGesturesEnabled(it) }
        }

        SettingsCard {
            SettingsSectionHeader("Subtitles", "Size, color, and background for direct-play subtitle tracks")
            PickerRow(Icons.Filled.FormatSize, "Size", scaleOptions.firstOrNull { it.second == subScale }?.first ?: "System") {
                scaleOptions.map { (label, value) -> label to { settingsViewModel.setSubtitleScale(value) } }
            }
            SettingsRowDivider()
            PickerRow(Icons.Filled.Brush, "Text Color", subColor.label) {
                SubtitleColor.entries.map { it.label to { settingsViewModel.setSubtitleColor(it) } }
            }
            SettingsRowDivider()
            PickerRow(Icons.Filled.Crop169, "Background", subBg.label) {
                SubtitleBackground.entries.map { it.label to { settingsViewModel.setSubtitleBackground(it) } }
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun PickerRow(icon: ImageVector, title: String, current: String, options: () -> List<Pair<String, () -> Unit>>) {
    val m = MarqueeTheme.palette
    var expanded by remember { mutableStateOf(false) }
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsIconTile(icon, m.ember, glyphSize = 18.dp)
        Spacer(Modifier.width(12.dp))
        Text(title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text, modifier = Modifier.weight(1f))
        Box {
            Text(
                current,
                style = MarqueeType.ui(14.sp, FontWeight.Medium),
                color = m.ember,
                modifier = Modifier.clickable(interaction, indication = null) { expanded = true }.padding(8.dp),
            )
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                options().forEach { (label, action) ->
                    DropdownMenuItem(text = { Text(label) }, onClick = { action(); expanded = false })
                }
            }
        }
    }
}

@Composable
private fun ToggleRow(icon: ImageVector, title: String, subtitle: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsIconTile(icon, m.ember, glyphSize = 18.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
            Text(subtitle, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        Spacer(Modifier.width(8.dp))
        Switch(
            modifier = Modifier.semantics { contentDescription = title },
            checked = checked,
            onCheckedChange = onChange,
            colors = SwitchDefaults.colors(checkedTrackColor = m.ember, checkedThumbColor = m.readableOnEmber),
        )
    }
}
