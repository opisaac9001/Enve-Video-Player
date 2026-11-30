package com.enve.video.core.downloads

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import dagger.hilt.android.AndroidEntryPoint
import javax.inject.Inject
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

// DownloadManager owns transfers; this service maintains foreground execution and notifications.
@AndroidEntryPoint
class DownloadForegroundService : Service() {

    @Inject lateinit var store: DownloadStore
    @Inject lateinit var downloadManager: DownloadManager

    private val scope = CoroutineScope(Dispatchers.Main)
    private var observer: Job? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        observer?.cancel()
        try {
            startForeground(NOTIFICATION_ID, buildNotification(0, 0f))
        } catch (e: IllegalStateException) {
            // Foreground execution can be refused; pause transfers so they remain resumable.
            scope.launch {
                try {
                    downloadManager.handleForegroundServiceTimeout()
                } finally {
                    stopSelf(startId)
                }
            }
            return START_NOT_STICKY
        }
        observer = scope.launch {
            store.activeDownloads.collect { active ->
                if (active.isEmpty()) {
                    stopForegroundCompat()
                    // startId-scoped so a start delivered meanwhile keeps the service alive.
                    stopSelf(startId)
                } else {
                    val progress = active.map { it.progress }.average().toFloat()
                    notificationManager().notify(NOTIFICATION_ID, buildNotification(active.size, progress))
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        observer?.cancel()
        super.onDestroy()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        observer?.cancel()
        scope.launch {
            try {
                downloadManager.handleForegroundServiceTimeout()
            } finally {
                // Unscoped: the system requires the service to stop after a timeout.
                stopSelf()
            }
        }
    }

    private fun buildNotification(count: Int, progress: Float): Notification {
        ensureChannel()
        val text = if (count == 0) "Preparing…" else "Downloading $count item${if (count == 1) "" else "s"}"
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Enve Video Player")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .setProgress(100, (progress * 100).toInt(), count == 0)
            .build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "Downloads", NotificationManager.IMPORTANCE_LOW)
            notificationManager().createNotificationChannel(channel)
        }
    }

    @Suppress("DEPRECATION")
    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            stopForeground(true)
        }
    }

    private fun notificationManager() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    companion object {
        private const val CHANNEL_ID = "enve_downloads"
        private const val NOTIFICATION_ID = 42

        fun start(context: Context) {
            val intent = Intent(context, DownloadForegroundService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }
}
