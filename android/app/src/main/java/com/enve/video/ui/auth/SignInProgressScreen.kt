package com.enve.video.ui.auth

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.GppGood
import androidx.compose.material.icons.outlined.OpenInBrowser
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.QuietButton
import com.enve.video.ui.marquee.ScreenGlow
import com.enve.video.ui.marquee.pressable

@Composable
fun SignInProgressScreen(
    pinCode: String,
    onReopenBrowser: () -> Unit,
    onCancel: () -> Unit,
) {
    val m = MarqueeTheme.palette
    Box(Modifier.fillMaxSize().background(m.bg)) {
        ScreenGlow(
            tint = m.ember,
            breathe = false,
            intensity = 0.4f,
            modifier = Modifier.fillMaxSize(),
        )
        Column(
            Modifier
                .fillMaxSize()
                .padding(horizontal = 24.dp)
                .navigationBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Spacer(Modifier.weight(1f))

            Icon(
                Icons.Outlined.GppGood,
                contentDescription = null,
                tint = m.ember,
                modifier = Modifier.size(52.dp),
            )
            Text("Sign in with Plex", style = MarqueeType.display(24.sp), color = m.text)
            Text(
                "Sign in at plex.tv to continue.",
                style = MarqueeType.ui(14.sp),
                color = m.textSecondary,
                textAlign = TextAlign.Center,
            )

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                pinCode.forEach { char ->
                    MarqueeChrome(
                        shape = MarqueeChromeShape.Rounded(10.dp),
                        fill = m.bgElevated,
                        stroke = m.hairline,
                        modifier = Modifier.width(40.dp).height(48.dp),
                    ) {
                        Text(
                            char.toString(),
                            fontSize = 19.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            color = m.text,
                            modifier = Modifier.align(Alignment.Center),
                        )
                    }
                }
            }

            CircularProgressIndicator(color = m.ember, modifier = Modifier.size(28.dp))
            Text("Waiting for sign-in…", style = MarqueeType.ui(12.sp), color = m.textTertiary)

            QuietButton(
                title = "Reopen Plex Sign-In",
                icon = Icons.Outlined.OpenInBrowser,
                onClick = onReopenBrowser,
            )

            Spacer(Modifier.weight(1f))

            val interaction = remember { MutableInteractionSource() }
            Text(
                "Cancel",
                style = MarqueeType.ui(15.sp, FontWeight.Medium),
                color = m.textSecondary,
                modifier = Modifier
                    .pressable(interaction)
                    .clickable(interaction, indication = null, onClick = onCancel)
                    .padding(8.dp),
            )
            Spacer(Modifier.height(16.dp))
        }
    }
}
