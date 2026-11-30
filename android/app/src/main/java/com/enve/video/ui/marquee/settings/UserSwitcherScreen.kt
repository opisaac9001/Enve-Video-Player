package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.enve.video.providers.plex.PlexHomeUser
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.settings.UserSwitcherViewModel

@Composable
fun UserSwitcherScreen(
    navController: NavController,
    viewModel: UserSwitcherViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    var pinUser by remember { mutableStateOf<PlexHomeUser?>(null) }

    LaunchedEffect(Unit) { viewModel.load() }
    LaunchedEffect(state.switched) { if (state.switched) navController.popBackStack() }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                GlyphButton(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Back", onClick = { navController.popBackStack() })
                Text("Switch User", style = MarqueeType.screenTitle, color = m.text)
            }
            Spacer(Modifier.height(8.dp))

            state.activeProfile?.let { active ->
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 24.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    PlexProfileAvatar(active.thumb, 44.dp, ringed = true)
                    Spacer(Modifier.width(12.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Overline("Watching as")
                        Text(active.name, style = MarqueeType.ui(17.sp, FontWeight.Medium), color = m.text)
                    }
                }
                Spacer(Modifier.height(16.dp))
            }

            Column(Modifier.padding(horizontal = 24.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                state.errorText?.let { Text(it, style = MarqueeType.ui(14.sp), color = m.textSecondary) }
                when {
                    state.isLoading -> Box(Modifier.fillMaxWidth().padding(top = 60.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(color = m.ember)
                    }
                    else -> state.users.forEach { user ->
                        PlexProfileRow(
                            user = user,
                            isActive = user.id == state.activeProfile?.id,
                            isSwitching = state.switchingUserId == user.id,
                            enabled = !state.isSwitching,
                            onClick = {
                                viewModel.clearError()
                                if (user.protected) pinUser = user
                                else viewModel.switchTo(user, null)
                            },
                        )
                    }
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
                viewModel.switchTo(user, pin)
            },
        )
    }
}
