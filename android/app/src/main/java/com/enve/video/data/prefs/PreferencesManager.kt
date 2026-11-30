package com.enve.video.data.prefs

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.floatPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.enve.video.ui.theme.EnveColors
import com.enve.video.ui.theme.ThemeMode
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "enve_video_prefs")

@Singleton
class PreferencesManager @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val themeModeKey = stringPreferencesKey("theme_mode")
    private val accentHexKey = stringPreferencesKey("accent_hex")
    private val qualityKey = stringPreferencesKey("playback_quality")
    private val allowPortraitKey = booleanPreferencesKey("allow_portrait")
    private val subtitleScaleKey = floatPreferencesKey("subtitle_scale")
    private val subtitleColorKey = stringPreferencesKey("subtitle_color")
    private val subtitleBackgroundKey = stringPreferencesKey("subtitle_background")
    private val downloadQualityKey = stringPreferencesKey("download_quality")
    private val preferredAudioKey = stringPreferencesKey("preferred_audio_language")
    private val preferredSubtitleKey = stringPreferencesKey("preferred_subtitle_language")
    private val swipeGesturesKey = booleanPreferencesKey("player_swipe_gestures_enabled")

    val themeMode: Flow<ThemeMode> = context.dataStore.data.map { prefs ->
        prefs[themeModeKey]?.let { stored -> ThemeMode.entries.firstOrNull { it.name == stored } }
            ?: ThemeMode.SYSTEM
    }

    val accentHex: Flow<String> = context.dataStore.data.map { prefs ->
        prefs[accentHexKey] ?: EnveColors.DEFAULT_ACCENT_HEX
    }

    suspend fun setThemeMode(mode: ThemeMode) {
        context.dataStore.edit { it[themeModeKey] = mode.name }
    }

    suspend fun setAccentHex(hex: String) {
        context.dataStore.edit { it[accentHexKey] = hex }
    }

    val quality: Flow<PlaybackQuality> = context.dataStore.data.map { prefs ->
        prefs[qualityKey]?.let { stored -> PlaybackQuality.entries.firstOrNull { it.name == stored } }
            ?: PlaybackQuality.AUTO
    }

    // Mirror the latest quality into a plain field so playback-URL building can
    // read it without blocking the calling (often Main) thread.
    @Volatile private var cachedQuality: PlaybackQuality = PlaybackQuality.AUTO
    init {
        CoroutineScope(Dispatchers.IO).launch { quality.collect { cachedQuality = it } }
    }

    suspend fun setQuality(quality: PlaybackQuality) {
        cachedQuality = quality
        context.dataStore.edit { it[qualityKey] = quality.name }
    }

    fun qualityBlocking(): PlaybackQuality = cachedQuality

    // Player locks landscape by default; opt in to allow portrait.
    val allowPortrait: Flow<Boolean> = context.dataStore.data.map { it[allowPortraitKey] ?: false }
    suspend fun setAllowPortrait(v: Boolean) { context.dataStore.edit { it[allowPortraitKey] = v } }

    // Right-side vertical volume + horizontal seek swipes; double-tap and pinch stay on.
    val swipeGesturesEnabled: Flow<Boolean> = context.dataStore.data.map { it[swipeGesturesKey] ?: true }
    suspend fun setSwipeGesturesEnabled(v: Boolean) { cachedSwipeGesturesEnabled = v; context.dataStore.edit { it[swipeGesturesKey] = v } }

    // Quality used for offline downloads (transcode fallback path).
    val downloadQuality: Flow<PlaybackQuality> = context.dataStore.data.map { prefs ->
        prefs[downloadQualityKey]?.let { s -> PlaybackQuality.entries.firstOrNull { it.name == s } } ?: PlaybackQuality.HIGH_8
    }
    suspend fun setDownloadQuality(q: PlaybackQuality) { context.dataStore.edit { it[downloadQualityKey] = q.name } }

    // Preferred audio/subtitle languages applied when a new item starts. Stored as a
    // lowercased language name ("english"), "off", or "" (Auto / server default).
    val preferredAudioLanguage: Flow<String> = context.dataStore.data.map { it[preferredAudioKey] ?: "" }
    suspend fun setPreferredAudioLanguage(v: String) { cachedPreferredAudio = v; context.dataStore.edit { it[preferredAudioKey] = v } }
    val preferredSubtitleLanguage: Flow<String> = context.dataStore.data.map { it[preferredSubtitleKey] ?: "" }
    suspend fun setPreferredSubtitleLanguage(v: String) { cachedPreferredSubtitle = v; context.dataStore.edit { it[preferredSubtitleKey] = v } }

    @Volatile var cachedPreferredAudio: String = ""; private set
    @Volatile var cachedPreferredSubtitle: String = ""; private set
    @Volatile var cachedDownloadQuality: PlaybackQuality = PlaybackQuality.HIGH_8; private set

    // Subtitle styling (applied to the player's SubtitleView for text tracks).
    val subtitleScale: Flow<Float> = context.dataStore.data.map { it[subtitleScaleKey] ?: 1.0f }
    suspend fun setSubtitleScale(v: Float) { context.dataStore.edit { it[subtitleScaleKey] = v } }

    val subtitleColor: Flow<SubtitleColor> = context.dataStore.data.map { prefs ->
        prefs[subtitleColorKey]?.let { s -> SubtitleColor.entries.firstOrNull { it.name == s } } ?: SubtitleColor.SYSTEM
    }
    suspend fun setSubtitleColor(c: SubtitleColor) { context.dataStore.edit { it[subtitleColorKey] = c.name } }

    val subtitleBackground: Flow<SubtitleBackground> = context.dataStore.data.map { prefs ->
        prefs[subtitleBackgroundKey]?.let { s -> SubtitleBackground.entries.firstOrNull { it.name == s } } ?: SubtitleBackground.SYSTEM
    }
    suspend fun setSubtitleBackground(b: SubtitleBackground) { context.dataStore.edit { it[subtitleBackgroundKey] = b.name } }

    @Volatile var cachedAllowPortrait: Boolean = false; private set
    @Volatile var cachedSwipeGesturesEnabled: Boolean = true; private set
    @Volatile var cachedSubtitleScale: Float = 1.0f; private set
    @Volatile var cachedSubtitleColor: SubtitleColor = SubtitleColor.SYSTEM; private set
    @Volatile var cachedSubtitleBackground: SubtitleBackground = SubtitleBackground.SYSTEM; private set
    init {
        val scope = CoroutineScope(Dispatchers.IO)
        scope.launch { allowPortrait.collect { cachedAllowPortrait = it } }
        scope.launch { swipeGesturesEnabled.collect { cachedSwipeGesturesEnabled = it } }
        scope.launch { subtitleScale.collect { cachedSubtitleScale = it } }
        scope.launch { subtitleColor.collect { cachedSubtitleColor = it } }
        scope.launch { subtitleBackground.collect { cachedSubtitleBackground = it } }
        scope.launch { preferredAudioLanguage.collect { cachedPreferredAudio = it } }
        scope.launch { preferredSubtitleLanguage.collect { cachedPreferredSubtitle = it } }
        scope.launch { downloadQuality.collect { cachedDownloadQuality = it } }
    }
}

// Curated language options for the preference pickers (value, label). Mirrors iOS.
val languageOptions: List<Pair<String, String>> = listOf(
    "" to "Auto", "english" to "English", "spanish" to "Spanish", "french" to "French",
    "german" to "German", "italian" to "Italian", "portuguese" to "Portuguese",
    "japanese" to "Japanese", "korean" to "Korean", "chinese" to "Chinese",
)

// Track languages arrive as names ("English") or ISO 639 codes ("en", "eng", "ger", "en-US");
// preferences are the lowercased English names from languageOptions.
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
fun matchesLanguagePreference(language: String?, preference: String): Boolean {
    val value = language?.trim()?.lowercase()?.takeIf { it.isNotEmpty() } ?: return false
    if (value == preference) return true
    val code = androidx.media3.common.util.Util.normalizeLanguageCode(value)
    return java.util.Locale.forLanguageTag(code).getDisplayLanguage(java.util.Locale.ENGLISH).lowercase() == preference
}

enum class SubtitleColor(val label: String) { SYSTEM("System"), WHITE("White"), YELLOW("Yellow"), CYAN("Cyan"), GREEN("Green") }
enum class SubtitleBackground(val label: String) { SYSTEM("System"), NONE("None"), TRANSLUCENT("Translucent"), SOLID("Solid Black") }

// Matches the iOS PlexVideoQuality ladder. maxBitrateKbps = 0 means no cap.
enum class PlaybackQuality(val displayName: String, val maxBitrateKbps: Int, val videoResolution: String) {
    AUTO("Auto", 0, "1920x1080"),
    ORIGINAL("Original", 0, "4096x2160"),
    HIGH_8("8 Mbps 1080p", 8000, "1920x1080"),
    MED_4("4 Mbps 720p", 4000, "1280x720"),
    MED_3("3 Mbps 720p", 3000, "1280x720"),
    LOW_2("2 Mbps 480p", 2000, "720x480"),
    LOW_1("1 Mbps 480p", 1000, "720x480"),
}
