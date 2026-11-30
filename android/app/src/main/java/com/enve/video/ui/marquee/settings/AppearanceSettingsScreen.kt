package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.DarkMode
import androidx.compose.material.icons.filled.LightMode
import androidx.compose.material.icons.filled.NightsStay
import androidx.compose.material.icons.filled.PhoneIphone
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.theme.EnveColors
import com.enve.video.ui.theme.ThemeMode
import com.enve.video.ui.theme.ThemeViewModel

@Composable
fun AppearanceSettingsScreen(
    onBack: () -> Unit,
    themeViewModel: ThemeViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val mode by themeViewModel.themeMode.collectAsStateWithLifecycle()
    val accentHex by themeViewModel.accentHex.collectAsStateWithLifecycle()

    SettingsSubScreen(title = "Appearance", onBack = onBack) {
        SettingsHero("Appearance", "Choose a theme and accent color for the whole app.")
        Spacer(Modifier.height(8.dp))

        SettingsCard {
            SettingsSectionHeader("App Theme", "System, light, dark, or pure black (OLED)")
            ThemeMode.entries.forEachIndexed { i, t ->
                if (i > 0) SettingsRowDivider()
                val selected = t == mode
                val interaction = remember { MutableInteractionSource() }
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable(interaction, indication = null) { themeViewModel.setThemeMode(t) }
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        Modifier.size(36.dp).clip(CircleShape).background(m.ember.copy(alpha = if (selected) 0.22f else 0.14f)),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(themeIcon(t), contentDescription = null, tint = if (selected) m.ember else m.textSecondary, modifier = Modifier.size(20.dp))
                    }
                    Spacer(Modifier.size(12.dp))
                    Text(t.displayName, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text, modifier = Modifier.weight(1f))
                    if (selected) Icon(Icons.Filled.Check, contentDescription = null, tint = m.ember, modifier = Modifier.size(20.dp))
                }
            }
        }

        SettingsCard {
            SettingsSectionHeader("Accent Color", "Used for highlights and controls")
            Row(
                Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                EnveColors.accentPresets.forEach { hex ->
                    val selected = hex.equals(accentHex, ignoreCase = true)
                    val interaction = remember { MutableInteractionSource() }
                    Box(
                        Modifier
                            .size(if (selected) 34.dp else 28.dp)
                            .clip(CircleShape)
                            .background(EnveColors.parseAccent(hex))
                            .border(if (selected) 2.5.dp else 0.dp, if (selected) m.text else Color.Transparent, CircleShape)
                            .clickable(interaction, indication = null) { themeViewModel.setAccentHex(hex) },
                    )
                }
            }
        }

        SettingsCard {
            SettingsSectionHeader("Preview")
            Column(
                Modifier.fillMaxWidth().padding(vertical = 12.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(Modifier.size(48.dp).clip(CircleShape).background(m.ember))
                Text(mode.displayName, style = MarqueeType.ui(12.sp), color = m.textSecondary)
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

private fun themeIcon(t: ThemeMode): ImageVector = when (t) {
    ThemeMode.SYSTEM -> Icons.Filled.PhoneIphone
    ThemeMode.LIGHT -> Icons.Filled.LightMode
    ThemeMode.DARK -> Icons.Filled.DarkMode
    ThemeMode.OLED -> Icons.Filled.NightsStay
}
