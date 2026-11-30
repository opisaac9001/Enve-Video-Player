package com.enve.video.ui.marquee.settings

import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.providers.silo.SiloProfile
import com.enve.video.ui.auth.AuthViewModel
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.settings.ProviderIcon
import com.enve.video.ui.settings.SettingsViewModel
import com.enve.video.ui.settings.SiloProfileSwitchState
import com.enve.video.ui.settings.brandColor
import com.enve.video.ui.settings.brandIcon
import com.enve.video.ui.sources.AddSourceViewModel

@Composable
fun SourcesHubScreen(
    authViewModel: AuthViewModel,
    onBack: () -> Unit,
    onConnectForm: (ConnectionType) -> Unit,
    onPlexManagement: () -> Unit,
    onSiloAdmin: () -> Unit,
    onVisibleLibraries: () -> Unit,
    settingsViewModel: SettingsViewModel = hiltViewModel(),
    addSourceViewModel: AddSourceViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val context = LocalContext.current
    val connections by settingsViewModel.connections.collectAsStateWithLifecycle()
    val diagnostic by settingsViewModel.sourceDiagnostic.collectAsStateWithLifecycle()
    val siloSwitch by settingsViewModel.siloProfileSwitch.collectAsStateWithLifecycle()
    var pendingRemoval by remember { mutableStateOf<ServerConnection?>(null) }
    val hasPlex = connections.any { it.type == ConnectionType.PLEX }

    val openBrowser: (String) -> Unit = { url ->
        context.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)))
    }
    val treePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val label = uri.lastPathSegment?.substringAfterLast(':')?.substringAfterLast('/') ?: "Local Storage"
            addSourceViewModel.connectLocal(uri.toString(), label)
        }
    }

    fun onTile(type: ConnectionType) {
        when (type) {
            ConnectionType.LOCAL -> treePicker.launch(null)
            ConnectionType.PLEX -> authViewModel.startSignIn(openBrowser)
            else -> onConnectForm(type)
        }
    }

    var showHelp by remember { mutableStateOf(false) }

    SettingsSubScreen(title = "Sources & Servers", onBack = onBack) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                SettingsHero("Sources & Servers", "All the places your media lives.")
            }
            GlyphButton(
                Icons.AutoMirrored.Filled.HelpOutline,
                contentDescription = "Help",
                onClick = { showHelp = true },
            )
        }
        Spacer(Modifier.height(8.dp))

        SettingsSectionHeader("Connected Sources")
        SettingsCard {
            if (connections.isEmpty()) {
                Column(
                    Modifier.fillMaxWidth().padding(vertical = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Icon(Icons.Filled.Storage, contentDescription = null, tint = m.textTertiary, modifier = Modifier.size(36.dp))
                    Text("No sources connected yet", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                    Text("Use the tiles below to get started.", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                }
            } else {
                connections.forEachIndexed { i, conn ->
                    if (i > 0) SettingsRowDivider()
                    SourceRow(
                        conn,
                        onTest = if (conn.type.isLibraryStyle) { { settingsViewModel.testConnection(conn) } } else null,
                        onSwitchProfile = if (conn.type == ConnectionType.SILO) { { settingsViewModel.openSiloProfileSwitcher(conn) } } else null,
                        onRemove = if (conn.type != ConnectionType.PLEX) { { pendingRemoval = conn } } else null,
                    )
                }
                if (hasPlex) {
                    SettingsRowDivider()
                    PlexSignOutRow { pendingRemoval = connections.first { it.type == ConnectionType.PLEX } }
                }
            }
        }

        SettingsCard {
            SettingsNavigationRow(
                title = "Visible Libraries",
                subtitle = "Choose which libraries appear in the app",
                icon = Icons.Outlined.Visibility,
                onClick = onVisibleLibraries,
            )
        }

        Spacer(Modifier.height(4.dp))
        Column(Modifier.padding(start = 4.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Add a Source", style = MarqueeType.ui(16.sp, FontWeight.SemiBold), color = m.text)
            Text("Connect a server, network share, or cloud account", style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        SourceTileGrid(onSelect = { onTile(it) })

        Spacer(Modifier.height(20.dp))
        Column(Modifier.padding(start = 4.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Server Admin", style = MarqueeType.ui(16.sp, FontWeight.SemiBold), color = m.text)
            Text("Account, servers, and users for providers with an admin API", style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        SettingsCard {
            SettingsNavigationRow(
                title = "Plex",
                subtitle = "Account, servers, and Home users",
                icon = ConnectionType.PLEX.brandIcon,
                iconColor = ConnectionType.PLEX.brandColor,
                onClick = onPlexManagement,
            )
            SettingsRowDivider()
            SettingsNavigationRow(
                title = "Silo",
                subtitle = "Native server dashboard",
                icon = ConnectionType.SILO.brandIcon,
                iconColor = ConnectionType.SILO.brandColor,
                onClick = onSiloAdmin,
            )
        }
        Spacer(Modifier.height(16.dp))
    }

    if (showHelp) {
        AlertDialog(
            onDismissRequest = { showHelp = false },
            confirmButton = { TextButton(onClick = { showHelp = false }) { Text("Got it", color = m.ember) } },
            title = { Text("Sources & Servers") },
            text = {
                Text(
                    "Connect the places your media lives. Media servers (Plex, Jellyfin, Emby) and local files merge into Home, Libraries, and Search. Network storage (WebDAV) is browsed in the Files tab. Add one from the tiles below.",
                )
            },
        )
    }

    pendingRemoval?.let { conn ->
        val isPlex = conn.type == ConnectionType.PLEX
        AlertDialog(
            onDismissRequest = { pendingRemoval = null },
            title = { Text(if (isPlex) "Sign out of Plex?" else "Remove ${conn.name}?") },
            text = {
                Text(if (isPlex) "This removes all Plex servers from this device." else "This removes the source and its saved credentials.")
            },
            confirmButton = {
                TextButton(onClick = {
                    pendingRemoval = null
                    if (isPlex) authViewModel.signOutOfPlex() else settingsViewModel.removeConnection(conn.id)
                }) { Text(if (isPlex) "Sign Out" else "Remove", color = m.statusError) }
            },
            dismissButton = { TextButton(onClick = { pendingRemoval = null }) { Text("Cancel", color = m.ember) } },
        )
    }

    diagnostic?.let { result ->
        AlertDialog(
            onDismissRequest = { settingsViewModel.clearSourceDiagnostic() },
            confirmButton = { TextButton(onClick = { settingsViewModel.clearSourceDiagnostic() }) { Text("OK", color = m.ember) } },
            title = { Text(result.title) },
            text = { Text(result.message) },
        )
    }

    siloSwitch?.let { switch ->
        SiloProfileSwitchDialog(
            state = switch,
            onSelect = { profile, pin -> settingsViewModel.selectSiloProfile(profile, pin) },
            onDismiss = { settingsViewModel.dismissSiloProfileSwitcher() },
        )
    }
}

// Switches the active Silo profile: tapping a PIN-less profile binds it
// immediately; a PIN-locked one reveals the PIN field and an Unlock button.
@Composable
private fun SiloProfileSwitchDialog(
    state: SiloProfileSwitchState,
    onSelect: (SiloProfile, String?) -> Unit,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    var selected by remember(state.connection.id) { mutableStateOf<SiloProfile?>(null) }
    var pin by remember(state.connection.id) { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Switch Silo Profile") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                state.profiles.forEach { profile ->
                    val isActive = profile.id == state.currentProfileId
                    val interaction = remember { MutableInteractionSource() }
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
                            .background(if (selected == profile) m.emberSoft else m.bgSunken)
                            .clickable(interaction, indication = null, enabled = !state.isBusy) {
                                pin = ""
                                selected = profile
                                if (!profile.hasPIN) onSelect(profile, null)
                            }
                            .padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Icon(
                            if (profile.hasPIN) Icons.Filled.Lock else Icons.Filled.Person,
                            contentDescription = null,
                            tint = if (selected == profile || isActive) m.ember else m.textSecondary,
                            modifier = Modifier.size(20.dp),
                        )
                        Text(profile.name, style = MarqueeType.ui(15.sp, FontWeight.Medium), color = m.text, modifier = Modifier.weight(1f))
                        if (isActive) Text("Current", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                    }
                }
                if (selected?.hasPIN == true) {
                    OutlinedTextField(
                        value = pin,
                        onValueChange = { pin = it },
                        label = { Text("Profile PIN") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                state.errorText?.let { Text(it, style = MarqueeType.ui(12.sp), color = m.statusError) }
            }
        },
        confirmButton = {
            if (selected?.hasPIN == true) {
                TextButton(
                    onClick = { selected?.let { onSelect(it, pin) } },
                    enabled = !state.isBusy && pin.isNotEmpty(),
                ) { Text("Unlock", color = m.ember) }
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel", color = m.ember) } },
    )
}

@Composable
private fun SourceRow(
    conn: ServerConnection,
    onTest: (() -> Unit)?,
    onSwitchProfile: (() -> Unit)? = null,
    onRemove: (() -> Unit)?,
) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(36.dp).clip(CircleShape).background(conn.type.brandColor.copy(alpha = 0.15f)),
            contentAlignment = Alignment.Center,
        ) {
            ProviderIcon(conn.type, size = 22.dp)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(conn.name, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text, maxLines = 1)
            Text(conn.type.displayName, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        if (onTest != null) {
            val interaction = remember { MutableInteractionSource() }
            Text(
                "Test",
                style = MarqueeType.ui(12.sp, FontWeight.SemiBold),
                color = m.ember,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(m.emberSoft)
                    .clickable(interaction, indication = null) { onTest() }
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
            Spacer(Modifier.width(8.dp))
        }
        if (onSwitchProfile != null) {
            GlyphButton(Icons.Filled.People, contentDescription = "Switch profile", size = 36.dp, glyphSize = 18.dp, onClick = onSwitchProfile)
            Spacer(Modifier.width(4.dp))
        }
        if (conn.type == ConnectionType.PLEX) {
            Text(
                "Connected",
                style = MarqueeType.ui(12.sp, FontWeight.SemiBold),
                color = m.statusOK,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(m.statusOK.copy(alpha = 0.15f))
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
        } else if (onRemove != null) {
            GlyphButton(Icons.Filled.Delete, contentDescription = "Remove", size = 36.dp, glyphSize = 18.dp, onClick = onRemove)
        }
    }
}

@Composable
private fun PlexSignOutRow(onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth()
            .clickable(interaction, indication = null) { onClick() }
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.AutoMirrored.Filled.Logout, contentDescription = null, tint = m.statusError, modifier = Modifier.size(24.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Sign Out of Plex", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.statusError)
            Text("Removes all Plex servers from this device", style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
    }
}
