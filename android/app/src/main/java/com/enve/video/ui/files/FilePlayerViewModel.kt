package com.enve.video.ui.files

import androidx.lifecycle.ViewModel
import com.enve.video.data.prefs.PreferencesManager
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject

@HiltViewModel
class FilePlayerViewModel @Inject constructor(
    private val prefs: PreferencesManager,
) : ViewModel() {
    val allowPortrait: Boolean get() = prefs.cachedAllowPortrait
    val swipeGesturesEnabled: Boolean get() = prefs.cachedSwipeGesturesEnabled
    val preferredAudioLanguage: String get() = prefs.cachedPreferredAudio
    val preferredSubtitleLanguage: String get() = prefs.cachedPreferredSubtitle
    val subtitleScale: Float get() = prefs.cachedSubtitleScale
    val subtitleColor get() = prefs.cachedSubtitleColor
    val subtitleBackground get() = prefs.cachedSubtitleBackground
}
