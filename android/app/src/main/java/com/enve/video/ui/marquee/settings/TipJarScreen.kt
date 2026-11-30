package com.enve.video.ui.marquee.settings

import android.app.Activity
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
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.settings.TipJarViewModel
import com.enve.video.ui.settings.TipTier

@Composable
fun TipJarScreen(
    onBack: () -> Unit,
    viewModel: TipJarViewModel = hiltViewModel(),
) {
    val m = MarqueeTheme.palette
    val state by viewModel.state.collectAsStateWithLifecycle()
    val activity = LocalContext.current as Activity

    SettingsSubScreen(title = "Tip Jar", onBack = onBack) {
        SettingsHero("Tip Jar", "Support the development of Enve Video Player.")
        Box(
            Modifier.padding(bottom = 10.dp).clip(RoundedCornerShape(8.dp))
                .background(m.emberSoft).padding(horizontal = 10.dp, vertical = 4.dp),
        ) { Text("100% optional", style = MarqueeType.ui(12.sp, FontWeight.SemiBold), color = m.ember) }

        SettingsCard {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(50.dp).clip(CircleShape).background(m.emberSoft), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Favorite, contentDescription = null, tint = m.ember, modifier = Modifier.size(24.dp))
                }
                Spacer(Modifier.width(12.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Support Development", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                    Text("Help keep Enve Video Player growing", style = MarqueeType.ui(13.sp), color = m.textSecondary)
                }
            }
            Text(
                "Your tips help support the continued development of Enve Video Player. Every contribution helps me dedicate more time to adding new features, fixing bugs, and making Enve the best video player it can be.",
                style = MarqueeType.ui(14.sp), color = m.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp),
            )
        }

        SettingsCard {
            SettingsSectionHeader("Choose an Amount")
            Column(Modifier.padding(horizontal = 12.dp).padding(bottom = 12.dp)) {
                TipTier.entries.forEach { tier ->
                    TipRow(
                        tier = tier,
                        price = state.prices[tier.productId]?.takeIf { it.isNotBlank() } ?: tier.fallbackPrice,
                        busy = state.purchasing == tier.productId,
                        onClick = { viewModel.purchase(activity, tier) },
                    )
                    Spacer(Modifier.height(8.dp))
                }
            }
        }

        SettingsCard {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Info, contentDescription = null, tint = Color(0xFF3B82F6), modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(12.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("Tips are optional", style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
                    Text("All features remain free regardless of tipping", style = MarqueeType.ui(12.sp), color = m.textSecondary)
                }
            }
            Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp)) {
                InfoRow(Icons.Filled.CheckCircle, "One-time payment (not a subscription)", Color(0xFF22C55E))
                InfoRow(Icons.Filled.Lock, "Secure payment via Google Play", Color(0xFF3B82F6))
                InfoRow(Icons.Filled.Favorite, "100% goes toward development", Color(0xFFEC4899))
            }
        }
        Spacer(Modifier.height(16.dp))
    }

    if (state.showThankYou) {
        AlertDialog(
            onDismissRequest = viewModel::dismissThankYou,
            confirmButton = { TextButton(onClick = viewModel::dismissThankYou) { Text("OK", color = m.ember) } },
            title = { Text("Thank You!") },
            text = { Text("Thank you so much for your generous support! It means the world and helps keep Enve Video Player development going strong.") },
        )
    }
    state.error?.let { msg ->
        AlertDialog(
            onDismissRequest = viewModel::dismissError,
            confirmButton = { TextButton(onClick = viewModel::dismissError) { Text("OK", color = m.ember) } },
            title = { Text("Purchase Error") },
            text = { Text(msg) },
        )
    }
}

@Composable
private fun TipRow(tier: TipTier, price: String, busy: Boolean, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(m.bgSunken)
            .clickable(interaction, indication = null, enabled = !busy) { onClick() }.padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(44.dp).clip(CircleShape).background(m.emberSoft), contentAlignment = Alignment.Center) {
            if (busy) CircularProgressIndicator(color = m.ember, modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
            else Icon(tier.icon, contentDescription = null, tint = m.ember, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(tier.title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
            Text(tier.description, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        Text(price, style = MarqueeType.ui(16.sp, FontWeight.SemiBold), color = m.ember)
    }
}

@Composable
private fun InfoRow(icon: ImageVector, text: String, color: Color) {
    val m = MarqueeTheme.palette
    Row(Modifier.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(10.dp))
        Text(text, style = MarqueeType.ui(12.sp), color = m.textSecondary)
    }
}

private val TipTier.icon: ImageVector
    get() = when (this) {
        TipTier.COFFEE -> Icons.Filled.LocalCafe
        TipTier.GENEROUS -> Icons.Filled.Coffee
        TipTier.VERY_GENEROUS -> Icons.Filled.Favorite
        TipTier.EXTREMELY_GENEROUS -> Icons.Filled.Star
    }
