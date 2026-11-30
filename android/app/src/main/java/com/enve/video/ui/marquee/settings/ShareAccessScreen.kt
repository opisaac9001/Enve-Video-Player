package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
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
import com.enve.video.ui.marquee.EmberButton
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.settings.ShareAccessViewModel

@Composable
fun ShareAccessScreen(
    navController: NavController,
    viewModel: ShareAccessViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    var email by remember { mutableStateOf("") }

    LaunchedEffect(Unit) { viewModel.load() }

    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding().padding(horizontal = 24.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                GlyphButton(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Back", onClick = { navController.popBackStack() })
                Text("Share Access", style = MarqueeType.screenTitle, color = m.text)
            }
            Spacer(Modifier.height(12.dp))

            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = email, onValueChange = { email = it },
                    label = { Text("Invite by email") }, singleLine = true,
                    modifier = Modifier.weight(1f),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = m.ember,
                        cursorColor = m.ember,
                        focusedLabelColor = m.ember,
                    ),
                )
                EmberButton(title = "Invite", onClick = { if (email.isNotBlank()) { viewModel.invite(email); email = "" } })
            }
            state.message?.let {
                Spacer(Modifier.height(8.dp))
                Text(it, style = MarqueeType.ui(13.sp, FontWeight.Medium), color = m.ember)
            }

            Spacer(Modifier.height(16.dp))
            Text("Shared Users", style = MarqueeType.ui(16.sp, FontWeight.SemiBold), color = m.text)
            Spacer(Modifier.height(10.dp))

            if (state.isLoading) {
                Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = m.ember)
                }
            } else if (state.users.isEmpty()) {
                Text("No users have access yet.", style = MarqueeType.ui(14.sp), color = m.textSecondary)
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.users.forEach { user ->
                        MarqueeChrome(
                            shape = MarqueeChromeShape.Rounded(Marquee.radiusInner),
                            fill = m.bgElevated,
                            stroke = m.hairline,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(
                                Modifier.fillMaxWidth().padding(start = 14.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f).padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(user.title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                                    user.email?.let { Text(it, style = MarqueeType.ui(12.sp), color = m.textSecondary) }
                                }
                                GlyphButton(
                                    Icons.Filled.Delete,
                                    contentDescription = "Remove",
                                    size = 40.dp,
                                    glyphSize = 18.dp,
                                    onClick = { viewModel.remove(user) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
