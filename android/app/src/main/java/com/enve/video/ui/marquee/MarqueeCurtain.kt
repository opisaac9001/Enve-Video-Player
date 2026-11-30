package com.enve.video.ui.marquee

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.navigation.NavController
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// Lights going down: dim the room to bgSunken for a beat before the player route
// takes the screen. iOS parity with CurtainTransition. Under low motion the dim
// is skipped and the player is presented immediately. Player launch sites call
// LocalPlayerCurtain instead of navigating to the player route directly.
val LocalPlayerCurtain = staticCompositionLocalOf<(String) -> Unit> { {} }

class PlayerCurtain(
    private val navController: NavController,
    private val scope: CoroutineScope,
    private val lowMotion: Boolean,
) {
    var dimmed by mutableStateOf(false)
        private set

    fun launch(route: String) {
        if (lowMotion) {
            navController.navigate(route)
            return
        }
        dimmed = true
        scope.launch {
            delay(250)
            navController.navigate(route)
            // Lift once the player owns the screen.
            delay(350)
            dimmed = false
        }
    }
}

@Composable
fun rememberPlayerCurtain(navController: NavController): PlayerCurtain {
    val scope = rememberCoroutineScope()
    val lowMotion = LocalLowMotion.current
    return remember(navController, lowMotion) { PlayerCurtain(navController, scope, lowMotion) }
}

@Composable
fun PlayerCurtain.Scrim() {
    val m = MarqueeTheme.palette
    val lowMotion = LocalLowMotion.current
    val alpha by animateFloatAsState(
        if (dimmed) 1f else 0f,
        if (lowMotion) snap() else tween(250),
        label = "curtain",
    )
    if (alpha > 0f) {
        Box(Modifier.fillMaxSize().background(m.bgSunken.copy(alpha = alpha)))
    }
}
