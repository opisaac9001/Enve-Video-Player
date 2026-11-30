package com.enve.video.ui.theme

import androidx.compose.ui.graphics.Color

enum class ThemeMode(val displayName: String) {
    SYSTEM("System"),
    LIGHT("Light"),
    DARK("Dark"),
    OLED("OLED"),
}

object EnveColors {
    const val DEFAULT_ACCENT_HEX = "F5921A"

    val accentPresets = listOf(
        "F5921A", "EF4444", "EC4899", "8B5CF6",
        "3B82F6", "14B8A6", "22C55E", "EAB308",
    )

    fun parseAccent(hex: String): Color {
        val clean = hex.removePrefix("#")
        val value = clean.toLongOrNull(16) ?: return parseAccent(DEFAULT_ACCENT_HEX)
        return Color(0xFF000000 or value)
    }
}
