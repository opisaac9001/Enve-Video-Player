package com.enve.video.ui.marquee.settings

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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.core.model.ConnectionType
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeChrome
import com.enve.video.ui.marquee.MarqueeChromeShape
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.pressable
import com.enve.video.ui.settings.ProviderIcon
import com.enve.video.ui.settings.brandColor
import com.enve.video.ui.settings.brandLogoRes
import com.enve.video.ui.settings.tileName

// Inline add-source picker: category sub-headers + 2-column tile grid.
@Composable
fun SourceTileGrid(onSelect: (ConnectionType) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        Category("Import Files", listOf(ConnectionType.LOCAL), onSelect)
        Category("Media Servers", listOf(ConnectionType.PLEX, ConnectionType.SILO, ConnectionType.JELLYFIN, ConnectionType.EMBY), onSelect)
        Category("Network Storage", listOf(ConnectionType.WEBDAV), onSelect)
    }
}

@Composable
private fun Category(title: String, types: List<ConnectionType>, onSelect: (ConnectionType) -> Unit) {
    Column {
        Overline(title, Modifier.padding(start = 4.dp, bottom = 12.dp))
        types.chunked(2).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                row.forEach { type ->
                    SourceTile(type, Modifier.weight(1f)) { onSelect(type) }
                }
                if (row.size == 1) Spacer(Modifier.weight(1f))
            }
            Spacer(Modifier.height(14.dp))
        }
    }
}

@Composable
private fun SourceTile(type: ConnectionType, modifier: Modifier, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    MarqueeChrome(
        shape = MarqueeChromeShape.Rounded(Marquee.radiusCard),
        fill = m.bgElevated,
        stroke = m.hairline,
        modifier = modifier
            .pressable(interaction)
            .clickable(interaction, indication = null, onClick = onClick),
    ) {
        Column(
            Modifier.fillMaxWidth().padding(vertical = 22.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Box(
                Modifier.size(60.dp).clip(CircleShape).background(type.brandColor.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center,
            ) {
                ProviderIcon(type, size = if (type.brandLogoRes != null) 34.dp else 28.dp)
            }
            Text(type.tileName, style = MarqueeType.ui(15.sp, FontWeight.SemiBold), color = m.text, maxLines = 1)
        }
    }
}
