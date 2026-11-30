package com.enve.video

import android.app.Activity
import android.app.Application
import android.net.ConnectivityManager
import android.net.Network
import android.os.Bundle
import com.enve.video.core.downloads.DownloadManager
import com.enve.video.core.downloads.OfflineProgressSync
import dagger.hilt.android.HiltAndroidApp
import javax.inject.Inject

@HiltAndroidApp
class EnveVideoApplication : Application() {

    @Inject lateinit var downloadManager: DownloadManager
    @Inject lateinit var offlineProgressSync: OfflineProgressSync

    override fun onCreate() {
        super.onCreate()
        downloadManager.reconcileStaleDownloads()
        replayOfflineProgressOnReconnect()
        warmCastContext()
    }

    // Startup, every foreground return and every regained network flush the queue.
    private fun replayOfflineProgressOnReconnect() {
        offlineProgressSync.requestFlush()
        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            override fun onActivityResumed(activity: Activity) = offlineProgressSync.requestFlush()
            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
            override fun onActivityStarted(activity: Activity) {}
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivityStopped(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {}
        })
        getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = offlineProgressSync.requestFlush()
        })
    }

    // Cast discovery starts as soon as the shared instance exists; failures are
    // swallowed for devices without Play Services (AOSP, e-ink).
    private fun warmCastContext() {
        Thread {
            runCatching {
                val availability = com.google.android.gms.common.GoogleApiAvailability.getInstance()
                if (availability.isGooglePlayServicesAvailable(this) ==
                    com.google.android.gms.common.ConnectionResult.SUCCESS
                ) {
                    com.google.android.gms.cast.framework.CastContext.getSharedInstance(this)
                }
            }
        }.start()
    }
}
