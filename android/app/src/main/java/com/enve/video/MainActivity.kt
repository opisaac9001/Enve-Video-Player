package com.enve.video

import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.SideEffect
import androidx.core.view.WindowCompat
import androidx.compose.runtime.getValue
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.ui.RootView
import com.enve.video.ui.auth.AuthViewModel
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.theme.ThemeViewModel
import com.enve.video.core.widgets.VideoWidgetTarget
import dagger.hilt.android.AndroidEntryPoint

@AndroidEntryPoint
class MainActivity : ComponentActivity() {
    // PiP bridge for the player screen. `isInPipMode` lets it hide its controls;
    // `onUserLeave` lets it enter PiP when the user presses Home (pre-Android-12,
    // where setAutoEnterEnabled isn't available).
    val isInPipMode = kotlinx.coroutines.flow.MutableStateFlow(false)
    var onUserLeave: (() -> Unit)? = null
    private val widgetTarget = kotlinx.coroutines.flow.MutableStateFlow<VideoWidgetTarget?>(null)

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        readWidgetTarget(intent)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        onUserLeave?.invoke()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        isInPipMode.value = isInPictureInPictureMode
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        readWidgetTarget(intent)
        enableEdgeToEdge()
        // Needed for the download-progress foreground-service notification on 13+.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 0)
        }
        setContent {
            val themeViewModel: ThemeViewModel = hiltViewModel()
            // Resolved at the activity root so every screen shares one instance.
            val authViewModel: AuthViewModel = hiltViewModel()
            val mode by themeViewModel.themeMode.collectAsStateWithLifecycle()
            val accentHex by themeViewModel.accentHex.collectAsStateWithLifecycle()
            MarqueeTheme(mode = mode, accentHex = accentHex) {
                val isInk = MarqueeTheme.palette.isInk
                SideEffect {
                    WindowCompat.getInsetsController(window, window.decorView).apply {
                        isAppearanceLightStatusBars = !isInk
                        isAppearanceLightNavigationBars = !isInk
                    }
                }
                val target by widgetTarget.collectAsStateWithLifecycle()
                RootView(authViewModel, target) { widgetTarget.value = null }
            }
        }
    }

    private fun readWidgetTarget(intent: android.content.Intent?) {
        if (intent == null) return
        val connectionId = intent.getStringExtra(EXTRA_CONNECTION_ID) ?: return
        val ratingKey = intent.getStringExtra(EXTRA_RATING_KEY) ?: return
        widgetTarget.value = VideoWidgetTarget(connectionId, ratingKey, intent.getStringExtra(EXTRA_TITLE).orEmpty())
    }

    companion object {
        const val EXTRA_CONNECTION_ID = "widget_connection_id"
        const val EXTRA_RATING_KEY = "widget_rating_key"
        const val EXTRA_TITLE = "widget_title"
    }
}
