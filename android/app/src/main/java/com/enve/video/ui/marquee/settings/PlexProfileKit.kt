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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil.compose.AsyncImage
import com.enve.video.providers.plex.PlexHomeUser
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.settings.UserSwitcherViewModel

@Composable
fun PlexProfileAvatar(thumb: String?, size: androidx.compose.ui.unit.Dp, ringed: Boolean = false) {
    val m = MarqueeTheme.palette
    val base = Modifier.size(size).clip(CircleShape).let {
        if (ringed) it.border(2.dp, m.ember, CircleShape) else it
    }
    if (thumb != null) {
        AsyncImage(model = thumb, contentDescription = null, modifier = base)
    } else {
        Box(base.background(m.bgSunken), contentAlignment = Alignment.Center) {
            Icon(
                Icons.Filled.Person,
                contentDescription = null,
                tint = m.textSecondary,
                modifier = Modifier.size(size * 0.5f),
            )
        }
    }
}

@Composable
fun PlexProfileRow(
    user: PlexHomeUser,
    isActive: Boolean,
    isSwitching: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    MarqueeChrome(
        shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
        fill = if (isActive) m.bgSunken else m.bgElevated,
        stroke = if (isActive) m.ember else m.hairline,
        modifier = Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clickable(interaction, indication = null, enabled = enabled && !isActive, onClick = onClick),
    ) {
        Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            PlexProfileAvatar(user.thumb, 40.dp, ringed = isActive)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(user.title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                if (isActive) Overline("Watching now")
            }
            if (user.admin) {
                Text("Owner", style = MarqueeType.ui(12.sp), color = m.textTertiary)
                Spacer(Modifier.width(8.dp))
            }
            when {
                isSwitching -> CircularProgressIndicator(color = m.ember, strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                isActive -> Icon(Icons.Filled.Check, contentDescription = "Active profile", tint = m.ember, modifier = Modifier.size(18.dp))
                user.protected -> Icon(Icons.Filled.Lock, contentDescription = "PIN required", tint = m.textTertiary, modifier = Modifier.size(16.dp))
            }
        }
    }
}

@Composable
fun PlexProfilePinDialog(
    user: PlexHomeUser,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    val m = MarqueeTheme.palette
    var pin by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Enter PIN for ${user.title}") },
        text = {
            OutlinedTextField(
                value = pin,
                onValueChange = { entry -> pin = entry.filter { it.isDigit() }.take(4) },
                label = { Text("4-digit PIN") },
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                singleLine = true,
            )
        },
        confirmButton = {
            TextButton(enabled = pin.length == 4, onClick = { onConfirm(pin) }) {
                Text("Switch", color = if (pin.length == 4) m.ember else m.textTertiary)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel", color = m.textSecondary) } },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlexProfileQuickAction(
    viewModel: UserSwitcherViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    var expanded by remember { mutableStateOf(false) }
    var pinUser by remember { mutableStateOf<PlexHomeUser?>(null) }

    if (state.activeProfile == null) return
    LaunchedEffect(Unit) { if (state.users.isEmpty()) viewModel.load() }
    if (state.isLoading || (state.users.size < 2 && state.errorText == null)) return

    val interaction = remember { MutableInteractionSource() }
    Box(
        Modifier
            .pressable(interaction)
            .semantics {
                role = Role.Button
                contentDescription = "Switch Plex profile. Current profile ${state.activeProfile?.name ?: "Plex"}"
            }
            .clickable(interaction, indication = null) { expanded = true },
    ) {
        PlexProfileAvatar(state.activeProfile?.thumb, 34.dp, ringed = true)
    }

    if (expanded) {
        ModalBottomSheet(
            onDismissRequest = { expanded = false },
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = m.bg,
            contentColor = m.text,
        ) {
            Column(
                Modifier.padding(horizontal = 24.dp).padding(bottom = 32.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text("Who's watching?", style = MarqueeType.display(22.sp, FontWeight.SemiBold), color = m.text)
                state.errorText?.let { Text(it, style = MarqueeType.ui(13.sp), color = m.textSecondary) }
                state.users.forEach { user ->
                    PlexProfileRow(
                        user = user,
                        isActive = user.id == state.activeProfile?.id,
                        isSwitching = state.switchingUserId == user.id,
                        enabled = !state.isSwitching,
                        onClick = {
                            if (user.protected) pinUser = user
                            else viewModel.switchTo(user, null) { expanded = false }
                        },
                    )
                }
            }
        }
    }

    pinUser?.let { user ->
        PlexProfilePinDialog(
            user = user,
            onDismiss = { pinUser = null },
            onConfirm = { pin ->
                pinUser = null
                viewModel.switchTo(user, pin) { expanded = false }
            },
        )
    }
}
