package com.enve.video.ui.marquee.settings

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Chat
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Numbers
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.PhoneAndroid
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.R
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType

@Composable
fun AboutScreen(onBack: () -> Unit) {
    val m = MarqueeTheme.palette
    val context = LocalContext.current
    val pkgInfo = runCatching { context.packageManager.getPackageInfo(context.packageName, 0) }.getOrNull()
    val version = pkgInfo?.versionName ?: "1.0"
    val build = pkgInfo?.let { androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(it).toString() } ?: "—"

    SettingsSubScreen(title = "About", onBack = onBack) {
        SettingsHero("About", "Enve Video Player — a cleaner way to watch your media.")
        Spacer(Modifier.height(8.dp))

        SettingsCard {
            SettingsSectionHeader("App Info")
            InfoRow("Version", version, Icons.Filled.Numbers, Color(0xFF3B82F6))
            SettingsRowDivider()
            InfoRow("Build", build, Icons.Filled.Build, m.ember)
            SettingsRowDivider()
            InfoRow("Platform", "Android", Icons.Filled.PhoneAndroid, Color(0xFF22C55E))
        }

        SettingsCard {
            Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Image(
                    painterResource(R.drawable.enve_video_logo),
                    contentDescription = null,
                    modifier = Modifier.size(64.dp),
                )
                Spacer(Modifier.width(12.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Enve Video Player", style = MarqueeType.display(18.sp), color = m.text)
                    Text("Plex, Jellyfin, Emby, WebDAV, and local files", style = MarqueeType.ui(13.sp), color = m.textSecondary)
                }
            }
            Text(
                "Enve Video Player is a multi-provider media client built for watching your library across Plex, Jellyfin, Emby, WebDAV-based cloud storage, and locally stored files — all from one app with a consistent OLED-dark design.",
                style = MarqueeType.ui(14.sp),
                color = m.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp),
            )
        }

        SettingsCard {
            SettingsSectionHeader("Features")
            Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
                FeatureRow(Icons.Filled.Storage, "Multi-Provider", "Plex, Jellyfin, Emby, WebDAV, and local files all in one app.")
                FeatureRow(Icons.Filled.Download, "Downloads & Offline", "Download movies and episodes to watch without a connection.")
                FeatureRow(Icons.Filled.PlayCircle, "Native Playback", "ExoPlayer plays HLS, MP4, MKV, AVI, and more — no extra app.")
                FeatureRow(Icons.Filled.Search, "Unified Search", "Search across all connected servers and libraries at once.")
                FeatureRow(Icons.Filled.Palette, "OLED Dark Design", "Orange accent, pure-black OLED mode, and animated gradient backgrounds.")
            }
        }

        SettingsCard {
            SettingsSectionHeader("Community")
            val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(interaction, indication = null, role = Role.Button) {
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://discord.gg/nXtASwRkQy"))) }
                    }
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    Modifier.size(34.dp).clip(RoundedCornerShape(9.dp)).background(Color(0xFF5865F2).copy(alpha = 0.18f)),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.AutoMirrored.Filled.Chat, contentDescription = null, tint = Color(0xFF5865F2), modifier = Modifier.size(20.dp))
                }
                Spacer(Modifier.width(12.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Discord", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                    Text("discord.gg/nXtASwRkQy", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                }
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun InfoRow(title: String, value: String, icon: ImageVector, color: Color) {
    val m = MarqueeTheme.palette
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        SettingsIconTile(icon, color, size = 32.dp, glyphSize = 18.dp)
        Spacer(Modifier.width(12.dp))
        Text(title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text, modifier = Modifier.weight(1f))
        Text(value, style = MarqueeType.ui(14.sp), color = m.textSecondary)
    }
}

@Composable
private fun FeatureRow(icon: ImageVector, title: String, description: String) {
    val m = MarqueeTheme.palette
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.Top) {
        SettingsIconTile(icon, m.ember, size = 32.dp, glyphSize = 18.dp)
        Spacer(Modifier.width(12.dp))
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
            Text(description, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
    }
}
