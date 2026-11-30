package com.enve.video.ui.marquee

import android.provider.Settings
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.enve.video.ui.theme.EnveColors
import com.enve.video.ui.theme.ThemeMode

object Marquee {
    val radiusPoster = 12.dp
    val radiusInner = 14.dp
    val radiusCard = 20.dp
    val radiusBar = 30.dp
    val outlineWidth = 1.5.dp
    val ledgeHeight = 7.dp
}

data class MarqueePalette(
    val isInk: Boolean,
    val bg: Color,
    val bgElevated: Color,
    val bgSunken: Color,
    val text: Color,
    val textSecondary: Color,
    val textTertiary: Color,
    val ember: Color,
    val emberSoft: Color,
    val hairline: Color,
    val onEmber: Color,
    val statusOK: Color,
    val statusWarn: Color,
    val statusError: Color,
    val outline: Color,
    val wood: Color,
    val woodLip: Color,
    val cream: Color,
    val caseShell: Color,
) {
    val readableOnEmber: Color get() = readableForeground(ember, dark = onEmber)

    companion object {
        fun ink(accent: Color) = MarqueePalette(
            isInk = true,
            bg = Color(0xFF2D2322),
            bgElevated = Color(0xFF3A2B26),
            bgSunken = Color(0xFF1C1513),
            text = Color(0xFFF8EAD0),
            textSecondary = Color(0xFFCDB894),
            textTertiary = Color(0xFF9A8569),
            ember = accent,
            emberSoft = accent.copy(alpha = 0.16f),
            hairline = Color(0xFFF6DEAA).copy(alpha = 0.12f),
            onEmber = Color(0xFF1C1513),
            statusOK = Color(0xFF9CC48A),
            statusWarn = Color(0xFFF4C05F),
            statusError = Color(0xFFE07A66),
            outline = Color(0xFF1C1513),
            wood = Color(0xFF794B31),
            woodLip = Color(0xFF9A6240),
            cream = Color(0xFFF6DEAA),
            caseShell = Color(0xFF1C1513),
        )

        fun oled(accent: Color) = ink(accent).copy(
            bg = Color.Black,
            bgElevated = Color(0xFF1E1714),
            bgSunken = Color.Black,
            emberSoft = accent.copy(alpha = 0.18f),
            hairline = Color(0xFFF6DEAA).copy(alpha = 0.14f),
            outline = Color(0xFF4A3830),
            wood = Color(0xFF6A4029),
            woodLip = Color(0xFF8E5A3A),
            caseShell = Color(0xFF2E231F),
        )

        fun paper(accent: Color) = MarqueePalette(
            isInk = false,
            bg = Color(0xFFF8EEDA),
            bgElevated = Color(0xFFFFF8EA),
            bgSunken = Color(0xFFEFDFC2),
            text = Color(0xFF2D2322),
            textSecondary = Color(0xFF6B5647),
            textTertiary = Color(0xFF9C8670),
            ember = deepened(accent),
            emberSoft = accent.copy(alpha = 0.14f),
            hairline = Color(0xFF2D2322).copy(alpha = 0.10f),
            onEmber = Color(0xFF1C1513),
            statusOK = Color(0xFF4F7942),
            statusWarn = Color(0xFFA8762A),
            statusError = Color(0xFFA8453A),
            outline = Color(0xFF1C1513).copy(alpha = 0.30f),
            wood = Color(0xFF8A5636),
            woodLip = Color(0xFFB07A50),
            cream = Color(0xFFF6DEAA),
            caseShell = Color(0xFF3A2B26),
        )

        private fun deepened(color: Color): Color {
            val hsv = FloatArray(3)
            android.graphics.Color.colorToHSV(color.toArgb(), hsv)
            hsv[1] = (hsv[1] * 1.08f).coerceAtMost(1f)
            hsv[2] *= 0.91f
            return Color(android.graphics.Color.HSVToColor(hsv))
        }
    }
}

fun readableForeground(
    on: Color,
    dark: Color = Color(0xFF1A120A),
    light: Color = Color(0xFFFFF7EA),
): Color {
    val luminance = 0.2126f * on.red + 0.7152f * on.green + 0.0722f * on.blue
    return if (luminance < 0.52f) light else dark
}

val LocalMarquee = staticCompositionLocalOf { MarqueePalette.ink(EnveColors.parseAccent(EnveColors.DEFAULT_ACCENT_HEX)) }

val LocalLowMotion = staticCompositionLocalOf { false }

object MarqueeTheme {
    val palette: MarqueePalette
        @Composable get() = LocalMarquee.current
}

@Composable
fun MarqueeTheme(
    mode: ThemeMode,
    accentHex: String,
    content: @Composable () -> Unit,
) {
    val accent = EnveColors.parseAccent(accentHex)
    val systemDark = isSystemInDarkTheme()
    val palette = remember(mode, accent, systemDark) {
        when (mode) {
            ThemeMode.LIGHT -> MarqueePalette.paper(accent)
            ThemeMode.DARK -> MarqueePalette.ink(accent)
            ThemeMode.OLED -> MarqueePalette.oled(accent)
            ThemeMode.SYSTEM -> if (systemDark) MarqueePalette.ink(accent) else MarqueePalette.paper(accent)
        }
    }
    val resolver = LocalContext.current.contentResolver
    val lowMotion = remember {
        Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    val scheme = if (palette.isInk) {
        darkColorScheme(
            primary = palette.ember,
            onPrimary = palette.readableOnEmber,
            background = palette.bg,
            surface = palette.bgElevated,
            onBackground = palette.text,
            onSurface = palette.text,
            onSurfaceVariant = palette.textSecondary,
            surfaceContainerLowest = palette.bgSunken,
            surfaceContainerLow = palette.bgElevated,
            surfaceContainer = palette.bgElevated,
            surfaceContainerHigh = palette.bgElevated,
            surfaceContainerHighest = palette.bgElevated,
            outline = palette.outline,
            outlineVariant = palette.hairline,
        )
    } else {
        lightColorScheme(
            primary = palette.ember,
            onPrimary = palette.readableOnEmber,
            background = palette.bg,
            surface = palette.bgElevated,
            onBackground = palette.text,
            onSurface = palette.text,
            onSurfaceVariant = palette.textSecondary,
            surfaceContainerLowest = palette.bgSunken,
            surfaceContainerLow = palette.bgElevated,
            surfaceContainer = palette.bgElevated,
            surfaceContainerHigh = palette.bgElevated,
            surfaceContainerHighest = palette.bgElevated,
            outline = palette.outline,
            outlineVariant = palette.hairline,
        )
    }
    CompositionLocalProvider(
        LocalMarquee provides palette,
        LocalLowMotion provides lowMotion,
    ) {
        MaterialTheme(colorScheme = scheme, typography = MarqueeMaterialTypography, content = content)
    }
}

private val MarqueeMaterialTypography = Typography(
    headlineLarge = MarqueeType.display(32.sp, FontWeight.Bold),
    headlineMedium = MarqueeType.display(22.sp, FontWeight.SemiBold),
    titleMedium = MarqueeType.ui(17.sp, FontWeight.SemiBold),
    bodyMedium = MarqueeType.ui(16.sp),
    labelMedium = MarqueeType.ui(12.sp, FontWeight.Medium),
)
