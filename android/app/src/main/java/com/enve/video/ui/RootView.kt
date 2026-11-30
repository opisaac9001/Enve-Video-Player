package com.enve.video.ui

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import android.net.Uri
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.enve.video.ui.auth.AuthState
import com.enve.video.ui.auth.AuthViewModel
import com.enve.video.ui.auth.ServerPickerScreen
import com.enve.video.ui.auth.SignInProgressScreen
import com.enve.video.ui.auth.SignInScreen
import com.enve.video.ui.marquee.LocalMarquee
import com.enve.video.core.widgets.VideoWidgetTarget

// Auth state → screen, mirroring iOS RootView.
@Composable
fun RootView(authViewModel: AuthViewModel, widgetTarget: VideoWidgetTarget? = null, consumeWidgetTarget: () -> Unit = {}) {
    val state by authViewModel.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val openBrowser: (String) -> Unit = { url ->
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }

    val marquee = LocalMarquee.current
    when (val s = state) {
        AuthState.Checking -> Box(Modifier.fillMaxSize().background(marquee.bg)) {
            CircularProgressIndicator(
                color = marquee.ember,
                modifier = Modifier.align(Alignment.Center),
            )
        }
        AuthState.SignedOut -> SignInScreen(
            onSignInWithPlex = { authViewModel.startSignIn(openBrowser) },
        )
        is AuthState.SigningIn -> SignInProgressScreen(
            pinCode = s.pinCode,
            onReopenBrowser = { openBrowser(s.authUrl) },
            onCancel = { authViewModel.cancelSignIn() },
        )
        is AuthState.PickingServer -> ServerPickerScreen(
            resolving = s.resolving,
            onRetry = { authViewModel.retryServerDiscovery() },
            onSignOut = { authViewModel.signOutOfPlex() },
        )
        AuthState.Authenticated -> EnveVideoRoot(authViewModel, widgetTarget, consumeWidgetTarget)
    }
}
