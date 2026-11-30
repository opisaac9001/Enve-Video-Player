package com.enve.video.ui.marquee

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

object MarqueeAdaptive {
    val tabletBreakpoint = 700.dp
    val readableWidth = 1040.dp

    fun isWide(width: Dp): Boolean = width >= tabletBreakpoint

    fun horizontalPadding(width: Dp): Dp = if (isWide(width)) 32.dp else 24.dp

    // Poster grid columns: 3 across on phones, density-scaled on wide layouts.
    fun posterColumnCount(width: Dp, compactFallback: Int = 3, maximum: Int = 6): Int {
        if (!isWide(width)) return compactFallback
        val available = (width - horizontalPadding(width) * 2).coerceAtLeast(320.dp)
        return (available.value / 150).toInt().coerceIn(compactFallback, maximum)
    }

    fun gridSpacing(width: Dp): Dp = if (isWide(width)) 16.dp else 12.dp

    // Tile width that fills a poster grid edge-to-edge inside the standard padding.
    fun posterTileWidth(width: Dp, columnCount: Int): Dp {
        val available = width - horizontalPadding(width) * 2 - gridSpacing(width) * (columnCount - 1)
        return (available / columnCount).coerceAtLeast(80.dp)
    }
}

// Cap a screen's main content at a readable width and center it on wide (tablet)
// layouts. A no-op on phones — their width is already under the cap — so grids
// measuring their own width via BoxWithConstraints stay correct. iOS parity with
// the Marquee readable pass.
fun Modifier.readableColumn(): Modifier = this
    .fillMaxWidth()
    .wrapContentWidth(Alignment.CenterHorizontally)
    .widthIn(max = MarqueeAdaptive.readableWidth)
