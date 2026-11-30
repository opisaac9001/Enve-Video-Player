package com.enve.video.core.playback

import android.app.PendingIntent
import android.app.RemoteAction
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon

// Rebuild PiP actions when playback state changes to keep the remote icon current.
object PipActions {
    const val ACTION_PLAY_PAUSE = "com.enve.video.action.PIP_PLAY_PAUSE"

    fun playPause(context: Context, isPlaying: Boolean): RemoteAction {
        val intent = PendingIntent.getBroadcast(
            context,
            0,
            Intent(ACTION_PLAY_PAUSE).setPackage(context.packageName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val icon = Icon.createWithResource(
            context,
            if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
        )
        val label = if (isPlaying) "Pause" else "Play"
        return RemoteAction(icon, label, label, intent)
    }
}
