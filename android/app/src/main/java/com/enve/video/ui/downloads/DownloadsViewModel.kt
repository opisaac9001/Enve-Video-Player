package com.enve.video.ui.downloads

import androidx.lifecycle.ViewModel
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadManager
import com.enve.video.core.downloads.DownloadRecord
import com.enve.video.core.downloads.DownloadStore
import com.enve.video.core.providers.ProviderRegistry
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.StateFlow

@HiltViewModel
class DownloadsViewModel @Inject constructor(
    private val store: DownloadStore,
    private val manager: DownloadManager,
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
) : ViewModel() {

    val downloads: StateFlow<List<DownloadRecord>> = store.downloads

    fun imageURL(record: DownloadRecord, width: Int, height: Int): String? {
        val path = record.thumbPath ?: return null
        val connection = connectionStore.connections.value?.firstOrNull { it.id == record.connectionId } ?: return null
        return registry.mediaProvider(connection)?.imageURL(path, width, height)
    }

    fun cancel(connectionId: String, ratingKey: String) = manager.cancel(connectionId, ratingKey)

    fun retry(connectionId: String, ratingKey: String) = manager.retry(connectionId, ratingKey)
}
