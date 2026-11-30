package com.enve.video.ui.marquee.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.ui.marquee.LocalBottomBarInset
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.flatEdge
import com.enve.video.ui.marquee.readableColumn
import com.enve.video.ui.marquee.pressable

@Composable
fun SettingsHero(title: String, subtitle: String) {
    val m = MarqueeTheme.palette
    Column(Modifier.padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Text(title, style = MarqueeType.display(30.sp), color = m.text, modifier = Modifier.semantics { heading() })
        Text(subtitle, style = MarqueeType.ui(14.sp), color = m.textSecondary)
    }
}

@Composable
fun SettingsCard(content: @Composable ColumnScope.() -> Unit) {
    val m = MarqueeTheme.palette
    val shape = RoundedCornerShape(Marquee.radiusCard)
    Column(
        Modifier
            .fillMaxWidth()
            .padding(bottom = 18.dp)
            .flatEdge(shape, m.outline)
            .clip(shape)
            .background(m.bgElevated)
            .border(Marquee.outlineWidth, m.outline, shape)
            .padding(vertical = 6.dp),
        content = content,
    )
}

@Composable
fun SettingsSectionHeader(title: String, subtitle: String? = null) {
    val m = MarqueeTheme.palette
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Overline(title, Modifier.semantics { heading() })
        subtitle?.let { Text(it, style = MarqueeType.ui(12.sp), color = m.textSecondary) }
    }
}

@Composable
fun SettingsIconTile(icon: ImageVector, tint: Color, size: Dp = 34.dp, glyphSize: Dp = 20.dp) {
    val shape = RoundedCornerShape(9.dp)
    Box(
        Modifier
            .size(size)
            .clip(shape)
            .background(tint.copy(alpha = 0.16f))
            .border(1.dp, tint.copy(alpha = 0.35f), shape),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(glyphSize))
    }
}

@Composable
fun SettingsNavigationRow(
    title: String,
    subtitle: String,
    icon: ImageVector,
    iconColor: Color? = null,
    onClick: () -> Unit,
) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick)
            .heightIn(min = 56.dp)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SettingsIconTile(icon, iconColor ?: m.ember)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MarqueeType.ui(16.sp, FontWeight.Medium), color = m.text)
            Text(subtitle, style = MarqueeType.ui(12.sp), color = m.textSecondary)
        }
        Icon(
            Icons.AutoMirrored.Outlined.KeyboardArrowRight,
            contentDescription = null,
            tint = m.textTertiary,
            modifier = Modifier.size(20.dp),
        )
    }
}

@Composable
fun SettingsDivider() {
    val m = MarqueeTheme.palette
    Box(Modifier.fillMaxWidth().padding(start = 62.dp, end = 16.dp).height(1.dp).background(m.hairline))
}

@Composable
fun SettingsRowDivider() = SettingsDivider()

// Pushed Settings sub-screen: ink surface + back-titled header + scroll.
@Composable
fun SettingsSubScreen(
    title: String,
    onBack: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val m = MarqueeTheme.palette
    val bottomInset = LocalBottomBarInset.current
    Box(Modifier.fillMaxSize().background(m.bg)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                GlyphButton(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Back", onClick = onBack)
                Text(
                    title,
                    style = MarqueeType.screenTitle,
                    color = m.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.semantics { heading() },
                )
            }
            Column(
                Modifier
                    .readableColumn()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 24.dp)
                    .padding(bottom = bottomInset + 16.dp),
            ) {
                Spacer(Modifier.height(8.dp))
                content()
            }
        }
    }
}
