package com.enve.video.ui.marquee

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowCircleDown
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.outlined.ArrowCircleDown
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.SmartDisplay
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

val LocalBottomBarInset = compositionLocalOf<Dp> { 0.dp }

enum class MarqueeTab(
    val route: String,
    val label: String,
    val glyph: ImageVector,
    val selectedGlyph: ImageVector,
) {
    Home("home", "Home", Icons.Outlined.Home, Icons.Filled.Home),
    Libraries("libraries", "Libraries", Icons.Outlined.GridView, Icons.Filled.GridView),
    Search("search", "Search", Icons.Outlined.Search, Icons.Filled.Search),
    Downloads("downloads", "Downloads", Icons.Outlined.ArrowCircleDown, Icons.Filled.ArrowCircleDown),
}

data class NowShowing(
    val id: String,
    val title: String,
    val caption: String,
    val artworkUrl: String?,
    val progress: Float,
    val onTap: () -> Unit,
)

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MarqueeBar(
    currentRoute: String?,
    nowShowing: NowShowing?,
    onTabSelected: (MarqueeTab) -> Unit,
    onHomeLongPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val m = MarqueeTheme.palette
    val shape = RoundedCornerShape(Marquee.radiusBar)
    val softShadow = Color.Black.copy(alpha = if (m.isInk) 0.28f else 0.10f)
    Box(
        modifier
            .navigationBarsPadding()
            .padding(horizontal = 16.dp)
            .padding(bottom = 10.dp)
            .widthIn(max = 560.dp)
            .fillMaxWidth()
            .shadow(12.dp, shape, clip = false, ambientColor = softShadow, spotColor = softShadow)
            .flatEdge(shape, m.outline)
            .clip(shape)
            .background(m.bgElevated)
            .border(Marquee.outlineWidth, m.outline, shape),
    ) {
        Box(
            Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .height(6.dp)
                .background(m.wood),
        )
        BoxWithConstraints(
            Modifier.padding(horizontal = 10.dp).padding(top = 8.dp, bottom = 10.dp).fillMaxWidth(),
        ) {
            val showing = nowShowing
            val stacked = showing != null && (maxWidth < 400.dp || LocalDensity.current.fontScale >= 1.5f)
            Column {
                if (stacked) {
                    Row(Modifier.fillMaxWidth()) { NowShowingPill(showing) }
                }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    if (showing != null && !stacked) {
                        NowShowingPill(showing)
                        Box(Modifier.padding(start = 8.dp, end = 2.dp)
                            .width(Marquee.outlineWidth).height(32.dp).background(m.outline))
                    }
                    MarqueeTab.entries.forEach { tab ->
                        TabItem(
                            tab = tab,
                            selected = currentRoute == tab.route,
                            compact = showing != null && !stacked,
                            onSelect = { onTabSelected(tab) },
                            onLongPress = if (tab == MarqueeTab.Home) onHomeLongPress else null,
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun RowScope.TabItem(
    tab: MarqueeTab,
    selected: Boolean,
    compact: Boolean,
    onSelect: () -> Unit,
    onLongPress: (() -> Unit)?,
) {
    val m = MarqueeTheme.palette
    val haptic = LocalHapticFeedback.current
    val showsLabel = !compact && LocalDensity.current.fontScale < 1.5f
    val highlight = RoundedCornerShape(Marquee.radiusInner)
    Box(
        (if (compact) Modifier.width(48.dp) else Modifier.weight(1f))
            .height(60.dp)
            .padding(horizontal = if (compact) 0.dp else 3.dp, vertical = 2.dp)
            .clip(highlight)
            .then(
                if (selected) {
                    Modifier
                        .background(m.cream.copy(alpha = if (m.isInk) 0.10f else 0.55f))
                        .border(1.dp, m.ember.copy(alpha = 0.45f), highlight)
                } else {
                    Modifier
                },
            )
            .combinedClickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = {
                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    onSelect()
                },
                onLongClick = onLongPress?.let {
                    {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        it()
                    }
                },
            )
            .clearAndSetSemantics {
                contentDescription = tab.label
                role = Role.Tab
                this.selected = selected
                onClick { onSelect(); true }
                onLongPress?.let { lp -> onLongClick { lp(); true } }
            },
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Icon(
                imageVector = if (selected) tab.selectedGlyph else tab.glyph,
                contentDescription = null,
                tint = if (selected) m.ember else m.textSecondary,
                modifier = Modifier.size(if (compact) 24.dp else 26.dp),
            )
            if (showsLabel) {
                Text(
                    tab.label,
                    style = MarqueeType.ui(12.sp, if (selected) FontWeight.Bold else FontWeight.Medium),
                    color = if (selected) m.text else m.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun RowScope.NowShowingPill(item: NowShowing) {
    val m = MarqueeTheme.palette
    val context = LocalContext.current
    val lowMotion = LocalLowMotion.current
    var tint by remember(item.id) { mutableStateOf(m.ember) }
    LaunchedEffect(item.id, item.artworkUrl) {
        tint = AmbientColorStore.resolve(context, item.id, item.artworkUrl, m.ember)
    }
    val interaction = remember { MutableInteractionSource() }
    val thumbShape = RoundedCornerShape(7.dp)
    Row(
        Modifier
            .weight(1f)
            .heightIn(min = 56.dp)
            .pressable(interaction)
            .clip(RoundedCornerShape(Marquee.radiusInner))
            .clickable(interaction, indication = null, onClick = item.onTap)
            .padding(start = 4.dp)
            .clearAndSetSemantics {
                contentDescription = "Resume ${item.title}, ${item.caption}"
                role = Role.Button
                onClick { item.onTap(); true }
            },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            Box(
                Modifier
                    .size(width = 56.dp, height = 32.dp)
                    .clip(thumbShape)
                    .background(m.bgSunken)
                    .border(1.dp, m.outline, thumbShape),
                contentAlignment = Alignment.Center,
            ) {
                if (item.artworkUrl != null) {
                    AsyncImage(
                        model = item.artworkUrl,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                    )
                } else {
                    Icon(
                        Icons.Outlined.SmartDisplay,
                        contentDescription = null,
                        tint = m.textTertiary,
                        modifier = Modifier.size(14.dp),
                    )
                }
            }
            Filmstrip(
                progress = item.progress,
                tint = tint,
                modifier = Modifier.width(56.dp),
                height = 2.5.dp,
            )
        }

        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(
                item.title,
                style = MarqueeType.display(15.sp, FontWeight.SemiBold),
                color = m.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .fillMaxWidth()
                    .then(if (lowMotion) Modifier else Modifier.basicMarquee()),
            )
            Text(
                item.caption,
                style = MarqueeType.ui(12.sp, FontWeight.Medium),
                color = m.textSecondary,
                maxLines = 1,
            )
        }

        Icon(
            Icons.Filled.PlayArrow,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(18.dp),
        )
    }
}
