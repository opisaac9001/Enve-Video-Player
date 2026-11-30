package com.enve.video.ui.auth

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.ui.marquee.MarqueeEmpty
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType

// Sign-in succeeded; shown while server discovery runs (resolving) or when
// it came back empty (offer retry / sign out). The success path skips this
// screen entirely — every discovered server is auto-connected, same as iOS.
@Composable
fun ServerPickerScreen(
    resolving: Boolean,
    onRetry: () -> Unit,
    onSignOut: () -> Unit,
) {
    val m = MarqueeTheme.palette
    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(
            Modifier.fillMaxSize().padding(horizontal = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            if (resolving) {
                CircularProgressIndicator(color = m.ember)
                Spacer(Modifier.size(16.dp))
                Text(
                    "Finding your Plex servers…",
                    style = MarqueeType.ui(14.sp),
                    color = m.textSecondary,
                )
            } else {
                MarqueeEmpty(
                    glyph = Icons.Outlined.Dns,
                    title = "No servers found",
                    line = "This Plex account has no reachable servers. Check that your server is online, then retry.",
                    actionTitle = "Retry",
                    action = onRetry,
                    secondaryActionTitle = "Sign out",
                    secondaryAction = onSignOut,
                )
            }
        }
    }
}
