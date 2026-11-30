package com.enve.video.ui.player

import android.app.Activity
import android.content.Context
import android.view.ContextThemeWrapper
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.fragment.app.FragmentActivity
import androidx.mediarouter.app.MediaRouteButton
import androidx.mediarouter.app.MediaRouteChooserDialog
import androidx.mediarouter.app.MediaRouteControllerDialog
import com.enve.video.R
import com.google.android.gms.cast.framework.CastButtonFactory
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability

// Compose wrapper for the Cast button. Hidden automatically when no receiver is
// on the network; no-op on devices without Play Services.
@Composable
fun CastButton(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val activity = context.findActivity() ?: return
    if (GoogleApiAvailability.getInstance()
            .isGooglePlayServicesAvailable(context) != ConnectionResult.SUCCESS
    ) {
        return
    }
    AndroidView(
        factory = {
            SafeMediaRouteButton(ContextThemeWrapper(activity, R.style.Theme_EnveCast)).apply {
                runCatching { CastButtonFactory.setUpMediaRouteButton(activity, this) }
            }
        },
        modifier = modifier,
    )
}

private fun Context.findActivity(): Activity? {
    var c: Context = this
    while (c is android.content.ContextWrapper) {
        if (c is Activity) return c
        c = c.baseContext
    }
    return null
}

// MediaRouteButton's built-in chooser needs a FragmentActivity; our host is a
// plain ComponentActivity, so fall back to showing the dialogs directly. The
// controller dialog is the only surface with "Stop casting".
private class SafeMediaRouteButton(context: Context) : MediaRouteButton(context) {
    override fun performClick(): Boolean {
        val handled = if (context.findActivity() is FragmentActivity) {
            runCatching { super.performClick() }.getOrDefault(false)
        } else {
            false
        }
        if (handled) return true
        val themed = ContextThemeWrapper(context, R.style.Theme_EnveCastDialog)
        val connected = runCatching {
            CastContext.getSharedInstance(context.applicationContext)
                .sessionManager.currentCastSession?.isConnected == true
        }.getOrDefault(false)
        runCatching {
            if (connected) {
                MediaRouteControllerDialog(themed).show()
            } else {
                MediaRouteChooserDialog(themed).apply { routeSelector = this@SafeMediaRouteButton.routeSelector }.show()
            }
        }
        return true
    }
}
