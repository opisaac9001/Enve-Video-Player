package com.enve.video.ui.marquee.settings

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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Autorenew
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.HourglassEmpty
import androidx.compose.material.icons.filled.Headset
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.Power
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.Security
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.R
import com.enve.video.providers.silo.SiloLibrary
import com.enve.video.providers.silo.SiloPlaybackSession
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.MarqueeChip
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.settings.SiloAdminAccessState
import com.enve.video.ui.settings.SiloAdminViewModel
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

// Require both the admin role and a successful protected request before showing controls.
@Composable
fun SiloAdminScreen(
    onBack: () -> Unit,
    viewModel: SiloAdminViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    var showRestartConfirmation by remember { mutableStateOf(false) }

    SettingsSubScreen(title = "Silo", onBack = onBack) {
        Column(Modifier.padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text("Silo Admin", style = MarqueeType.display(30.sp), color = m.text)
            Text(
                "Server controls are available only after Enve confirms this Silo account is a server admin.",
                style = MarqueeType.ui(14.sp), color = m.textSecondary,
            )
            AccessBadge(state.accessState)
        }
        Spacer(Modifier.height(8.dp))

        if (state.connections.isEmpty()) {
            EmptyState()
        } else {
            ConnectionPicker(
                state = state,
                onSelect = { viewModel.selectConnection(it) },
                onRefresh = { viewModel.refresh() },
            )
            when (val access = state.accessState) {
                SiloAdminAccessState.Checking -> VerifyingCard()
                is SiloAdminAccessState.Denied -> LockedCard(access.username, access.role) { viewModel.refresh() }
                is SiloAdminAccessState.Failed -> FailedCard(access.message) { viewModel.refresh() }
                SiloAdminAccessState.Granted -> {
                    AdminSummaryCard(state.adminUser?.let { "${it.username} • ${it.role}" })
                    state.errorMessage?.let { AdminErrorBanner(it) }
                    StatusCard(state)
                    StatsCard(state)
                    SessionsCard(state.sessions)
                    LibrariesCard(state.libraries)
                    ActionsCard(
                        onScan = { viewModel.scanLibraries() },
                        onCancelScan = { viewModel.cancelScan() },
                        onRestart = { showRestartConfirmation = true },
                    )
                }
            }
        }
        Spacer(Modifier.height(16.dp))
    }

    if (showRestartConfirmation) {
        AlertDialog(
            onDismissRequest = { showRestartConfirmation = false },
            title = { Text("Restart Silo") },
            text = { Text("This asks the Silo server to restart.") },
            confirmButton = {
                TextButton(onClick = {
                    showRestartConfirmation = false
                    viewModel.restartServer()
                }) { Text("Restart Server", color = m.statusError) }
            },
            dismissButton = {
                TextButton(onClick = { showRestartConfirmation = false }) { Text("Cancel", color = m.ember) }
            },
        )
    }
}

@Composable
private fun AccessBadge(access: SiloAdminAccessState) {
    val m = MarqueeTheme.palette
    val (label, tint) = when (access) {
        SiloAdminAccessState.Checking -> "Checking Access" to m.textSecondary
        SiloAdminAccessState.Granted -> "Admin Confirmed" to m.statusOK
        is SiloAdminAccessState.Denied -> "Locked" to m.statusWarn
        is SiloAdminAccessState.Failed -> "Needs Attention" to m.statusWarn
    }
    Text(
        label,
        style = MarqueeType.ui(12.sp, FontWeight.SemiBold),
        color = tint,
        modifier = Modifier
            .padding(top = 4.dp)
            .clip(RoundedCornerShape(8.dp))
            .background(tint.copy(alpha = 0.15f))
            .padding(horizontal = 10.dp, vertical = 4.dp),
    )
}

@Composable
private fun EmptyState() {
    val m = MarqueeTheme.palette
    SettingsCard {
        Column(
            Modifier.fillMaxWidth().padding(vertical = 20.dp, horizontal = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Image(
                painterResource(R.drawable.logo_silo), contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier.size(48.dp),
                alpha = 0.7f,
            )
            Text("No Silo Server Connected", style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text)
            Text(
                "Add a Silo source first, then return here for admin controls.",
                style = MarqueeType.ui(12.sp), color = m.textSecondary, textAlign = TextAlign.Center,
            )
        }
    }
}

@Composable
private fun ConnectionPicker(
    state: com.enve.video.ui.settings.SiloAdminUiState,
    onSelect: (String) -> Unit,
    onRefresh: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val busy = state.isLoading || state.accessState == SiloAdminAccessState.Checking
    SettingsCard {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Image(
                painterResource(R.drawable.logo_silo), contentDescription = null,
                contentScale = ContentScale.Fit, modifier = Modifier.size(32.dp),
            )
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Server", style = MarqueeType.ui(15.sp, FontWeight.Medium), color = m.text)
                Text(
                    state.selectedConnection?.url ?: "",
                    style = MarqueeType.ui(12.sp), color = m.textSecondary, maxLines = 1,
                )
            }
            GlyphButton(
                if (busy) Icons.Filled.HourglassEmpty else Icons.Filled.Refresh,
                contentDescription = "Refresh dashboard",
            ) { if (!busy) onRefresh() }
        }
        if (state.connections.size > 1) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                state.connections.forEach { connection ->
                    MarqueeChip(
                        title = connection.name,
                        isSelected = connection.id == state.selectedConnection?.id,
                    ) { onSelect(connection.id) }
                }
            }
        }
    }
}

@Composable
private fun VerifyingCard() {
    val m = MarqueeTheme.palette
    SettingsCard {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            CircularProgressIndicator(color = m.ember, modifier = Modifier.size(22.dp), strokeWidth = 2.dp)
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Confirming Admin Access", style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text)
                Text(
                    "Enve is checking the Silo account role and probing a protected admin endpoint.",
                    style = MarqueeType.ui(12.sp), color = m.textSecondary,
                )
            }
        }
    }
}

@Composable
private fun LockedCard(username: String, role: String, onRetry: () -> Unit) {
    val m = MarqueeTheme.palette
    SettingsCard {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                IconCircle(Icons.Filled.Security, m.statusWarn)
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Admin Access Required", style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text)
                    Text("Signed in as $username", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                }
            }
            Text(
                "This Silo account reports the role \"${role.ifEmpty { "user" }}\". Enve only shows server controls after Silo confirms the account has the admin role.",
                style = MarqueeType.ui(14.sp), color = m.textSecondary,
            )
            RetryLink("Check Again", onRetry)
        }
    }
}

@Composable
private fun FailedCard(message: String, onRetry: () -> Unit) {
    val m = MarqueeTheme.palette
    SettingsCard {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(Icons.Filled.Warning, contentDescription = null, tint = m.statusWarn, modifier = Modifier.size(24.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Could Not Confirm Access", style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text)
                    Text(message, style = MarqueeType.ui(12.sp), color = m.textSecondary)
                }
            }
            RetryLink("Retry", onRetry)
        }
    }
}

@Composable
private fun RetryLink(title: String, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.clickable(interaction, indication = null, onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(Icons.Filled.Refresh, contentDescription = null, tint = m.ember, modifier = Modifier.size(16.dp))
        Text(title, style = MarqueeType.ui(14.sp, FontWeight.SemiBold), color = m.ember)
    }
}

@Composable
private fun AdminSummaryCard(subtitle: String?) {
    val m = MarqueeTheme.palette
    SettingsCard {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            IconCircle(Icons.Filled.VerifiedUser, m.statusOK)
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Server Admin Confirmed", style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text)
                Text(
                    subtitle ?: "Protected admin API accepted this session",
                    style = MarqueeType.ui(12.sp), color = m.textSecondary,
                )
            }
        }
    }
}

@Composable
private fun AdminErrorBanner(message: String) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(bottom = 14.dp).clip(RoundedCornerShape(12.dp))
            .background(m.statusWarn.copy(alpha = 0.14f)).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.Warning, contentDescription = null, tint = m.statusWarn, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(message, style = MarqueeType.ui(14.sp), color = m.text)
    }
}

@Composable
private fun StatusCard(state: com.enve.video.ui.settings.SiloAdminUiState) {
    SettingsCard {
        SettingsSectionHeader("Server Status")
        val status = state.status
        if (status != null) {
            MetricRow("Started", formatStartedAt(status.startedAt), Icons.Filled.Power)
            SettingsRowDivider()
            MetricRow(
                "Restart Required",
                if (status.restartRequired) status.restartRequiredReason ?: "Yes" else "No",
                Icons.Filled.Autorenew,
            )
            SettingsRowDivider()
            MetricRow("Restart Requested", if (status.restartRequested) "Yes" else "No", Icons.Filled.RestartAlt)
        } else {
            LoadingRow()
        }
    }
}

@Composable
private fun StatsCard(state: com.enve.video.ui.settings.SiloAdminUiState) {
    val context = LocalContext.current
    SettingsCard {
        SettingsSectionHeader("Catalog")
        val stats = state.stats
        if (stats != null) {
            MetricRow("Items", "${stats.totalItems}", Icons.Filled.VideoLibrary)
            SettingsRowDivider()
            MetricRow("Movies", "${stats.totalMovies}", Icons.Filled.Movie)
            SettingsRowDivider()
            MetricRow("Shows", "${stats.totalShows}", Icons.Filled.Tv)
            SettingsRowDivider()
            MetricRow("Files", "${stats.totalFiles}", Icons.Filled.Description)
            SettingsRowDivider()
            MetricRow(
                "Storage",
                android.text.format.Formatter.formatFileSize(context, stats.totalStorageBytes),
                Icons.Filled.Storage,
            )
            SettingsRowDivider()
            MetricRow("Users", "${stats.totalUsers}", Icons.Filled.People)
        } else {
            LoadingRow()
        }
    }
}

@Composable
private fun SessionsCard(sessions: List<SiloPlaybackSession>) {
    val m = MarqueeTheme.palette
    SettingsCard {
        SettingsSectionHeader("Active Sessions")
        if (sessions.isEmpty()) {
            Text(
                "No active streams",
                style = MarqueeType.ui(14.sp), color = m.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            )
        } else {
            sessions.forEachIndexed { index, session ->
                if (index > 0) SettingsRowDivider()
                SessionRow(session)
            }
        }
    }
}

@Composable
private fun SessionRow(session: SiloPlaybackSession) {
    val m = MarqueeTheme.palette
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                session.mediaTitle,
                style = MarqueeType.ui(14.sp, FontWeight.SemiBold), color = m.text,
                maxLines = 1, modifier = Modifier.weight(1f),
            )
            Text(
                if (session.isPaused) "Paused" else "Playing",
                style = MarqueeType.ui(12.sp, FontWeight.Medium),
                color = if (session.isPaused) m.textSecondary else m.statusOK,
            )
        }
        Text(
            listOfNotNull(session.username, session.profileName, session.clientName).joinToString(" • "),
            style = MarqueeType.ui(12.sp), color = m.textSecondary, maxLines = 1,
        )
        Text(
            "${formatSeconds(session.positionSeconds)} • ${session.playMethod}",
            style = MarqueeType.ui(11.sp), color = m.textTertiary,
        )
    }
}

@Composable
private fun LibrariesCard(libraries: List<SiloLibrary>) {
    val m = MarqueeTheme.palette
    SettingsCard {
        SettingsSectionHeader("Libraries")
        if (libraries.isEmpty()) {
            Text(
                "No libraries returned",
                style = MarqueeType.ui(14.sp), color = m.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            )
        } else {
            libraries.forEachIndexed { index, library ->
                if (index > 0) SettingsRowDivider()
                LibraryRow(library)
            }
        }
    }
}

@Composable
private fun LibraryRow(library: SiloLibrary) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(library.type.siloAdminLibraryIcon, contentDescription = null, tint = m.ember, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(library.name, style = MarqueeType.ui(14.sp, FontWeight.Medium), color = m.text)
            Text(library.type, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        if (!library.enabled) {
            Text("Disabled", style = MarqueeType.ui(12.sp), color = m.statusWarn)
        }
    }
}

@Composable
private fun ActionsCard(onScan: () -> Unit, onCancelScan: () -> Unit, onRestart: () -> Unit) {
    val m = MarqueeTheme.palette
    SettingsCard {
        SettingsSectionHeader("Actions")
        ActionRow("Scan Libraries", "Ask Silo to scan all configured libraries", Icons.Filled.Sync, m.ember, onScan)
        SettingsRowDivider()
        ActionRow("Cancel Scan", "Cancel the current Silo scan job", Icons.Filled.Cancel, m.ember, onCancelScan)
        SettingsRowDivider()
        ActionRow("Restart Server", "Request a Silo server restart", Icons.Filled.RestartAlt, m.statusError, onRestart)
    }
}

@Composable
private fun ActionRow(title: String, subtitle: String, icon: ImageVector, tint: Color, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clickable(interaction, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsIconTile(icon, tint)
        Spacer(Modifier.width(12.dp))
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = if (tint == m.statusError) tint else m.text)
            Text(subtitle, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
    }
}

@Composable
private fun MetricRow(title: String, value: String, icon: ImageVector) {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(icon, contentDescription = null, tint = m.ember, modifier = Modifier.size(20.dp))
        Text(title, style = MarqueeType.ui(14.sp, FontWeight.Medium), color = m.text, modifier = Modifier.weight(1f))
        Text(value, style = MarqueeType.ui(14.sp), color = m.textSecondary, textAlign = TextAlign.End)
    }
}

@Composable
private fun LoadingRow() {
    val m = MarqueeTheme.palette
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        CircularProgressIndicator(color = m.ember, modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
        Text("Loading…", style = MarqueeType.ui(14.sp), color = m.textSecondary)
    }
}

@Composable
private fun IconCircle(icon: ImageVector, tint: Color) {
    Box(
        Modifier.size(44.dp).clip(CircleShape).background(tint.copy(alpha = 0.15f)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
    }
}

private val String.siloAdminLibraryIcon: ImageVector
    get() {
        val value = lowercase()
        return when {
            value.contains("movie") -> Icons.Filled.Movie
            value.contains("series") || value.contains("show") || value.contains("tv") -> Icons.Filled.Tv
            value.contains("audio") -> Icons.Filled.Headset
            value.contains("book") -> Icons.AutoMirrored.Filled.MenuBook
            else -> Icons.Filled.Folder
        }
    }

private fun formatStartedAt(iso: String): String =
    runCatching {
        DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
            .withZone(ZoneId.systemDefault())
            .format(Instant.parse(iso))
    }.getOrDefault(iso)

private fun formatSeconds(value: Double): String {
    val seconds = value.toInt()
    return "%d:%02d:%02d".format(seconds / 3600, (seconds / 60) % 60, seconds % 60)
}
