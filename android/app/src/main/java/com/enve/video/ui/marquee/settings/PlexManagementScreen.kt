package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.GroupAdd
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.SwitchAccount
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.core.model.ConnectionType
import com.enve.video.ui.auth.AuthViewModel
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.settings.SettingsViewModel

// Server Admin → Plex: account, servers, Home users, sharing.
@Composable
fun PlexManagementScreen(
    onBack: () -> Unit,
    onSwitchUser: () -> Unit,
    onShareAccess: () -> Unit,
    authViewModel: AuthViewModel,
    settingsViewModel: SettingsViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val connections by settingsViewModel.connections.collectAsStateWithLifecycle()
    val refresh by authViewModel.serverRefresh.collectAsStateWithLifecycle()
    val plexServers = connections.filter { it.type == ConnectionType.PLEX }
    val accountName = plexServers.firstOrNull()?.username

    SettingsSubScreen(title = "Plex", onBack = onBack) {
        SettingsCard {
            SettingsSectionHeader("Account")
            Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(accountName ?: "Plex account", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                Text("Signed in", style = MarqueeType.ui(12.sp), color = m.textSecondary)
            }
        }

        SettingsCard {
            SettingsSectionHeader("Servers", "${plexServers.size} server${if (plexServers.size == 1) "" else "s"}")
            plexServers.forEachIndexed { i, server ->
                if (i > 0) SettingsRowDivider()
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(server.name, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                    Text(server.url, style = MarqueeType.ui(12.sp), color = m.textSecondary, maxLines = 1)
                }
            }
            if (plexServers.isNotEmpty()) SettingsRowDivider()
            RefreshServersRow(isRefreshing = refresh.isRefreshing, onClick = authViewModel::refreshPlexServers)
            refresh.errorText?.let {
                Text(
                    it,
                    style = MarqueeType.ui(12.sp),
                    color = m.statusWarn,
                    modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                )
            }
        }

        SettingsCard {
            SettingsSectionHeader("Users & Sharing")
            SettingsNavigationRow(
                title = "Switch User",
                subtitle = "Change the active Plex Home user",
                icon = Icons.Filled.SwitchAccount,
                onClick = onSwitchUser,
            )
            SettingsRowDivider()
            SettingsNavigationRow(
                title = "Share Access",
                subtitle = "Invite and manage shared users",
                icon = Icons.Filled.GroupAdd,
                onClick = onShareAccess,
            )
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
private fun RefreshServersRow(isRefreshing: Boolean, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clickable(interaction, indication = null, enabled = !isRefreshing, role = Role.Button, onClick = onClick)
            .heightIn(min = 56.dp)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsIconTile(Icons.Filled.Refresh, m.ember)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Refresh Servers", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
            Text(
                if (isRefreshing) "Checking plex.tv…" else "Pick up servers newly shared with this account",
                style = MarqueeType.ui(12.sp),
                color = m.textSecondary,
            )
        }
        if (isRefreshing) {
            CircularProgressIndicator(color = m.ember, modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
        }
    }
}
