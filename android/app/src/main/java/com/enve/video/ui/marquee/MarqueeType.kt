package com.enve.video.ui.marquee

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp

object MarqueeType {
    fun display(size: TextUnit, weight: FontWeight = FontWeight.Bold) = TextStyle(
        fontFamily = FontFamily.Serif,
        fontWeight = weight,
        fontSize = size,
    )

    fun ui(size: TextUnit, weight: FontWeight = FontWeight.Normal) = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = weight,
        fontSize = size,
    )

    val screenTitle = display(32.sp)
    val itemTitle = display(22.sp, FontWeight.SemiBold)
    val body = ui(16.sp)
    val caption = ui(13.sp)
}

@Composable
fun Overline(
    text: String,
    modifier: Modifier = Modifier,
    color: Color? = null,
    maxLines: Int = Int.MAX_VALUE,
) {
    Text(
        text.uppercase(),
        style = MarqueeType.ui(11.sp, FontWeight.SemiBold).copy(letterSpacing = 1.6.sp),
        color = color ?: MarqueeTheme.palette.textSecondary,
        maxLines = maxLines,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier,
    )
}
