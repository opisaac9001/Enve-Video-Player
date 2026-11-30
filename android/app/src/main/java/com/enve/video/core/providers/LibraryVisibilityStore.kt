package com.enve.video.core.providers

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringSetPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn

private val Context.libraryVisibilityDataStore: DataStore<Preferences> by preferencesDataStore(name = "enve_video_library_visibility")

// Scope hidden library IDs by connection to avoid collisions across servers.
@Singleton
class LibraryVisibilityStore @Inject constructor(
    @ApplicationContext private val context: Context,
    private val refreshEvents: RefreshEvents,
) {
    private val key = stringSetPreferencesKey("hidden_libraries")
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    val hidden: StateFlow<Set<String>?> = context.libraryVisibilityDataStore.data
        .map { prefs -> prefs[key] ?: emptySet() }
        .stateIn(scope, SharingStarted.Eagerly, null)

    suspend fun awaitLoaded(): Set<String> = hidden.first { it != null } ?: emptySet()

    // Hub items carry raw keys; check both raw and provider-scoped library IDs.
    fun isHidden(connectionId: String, libraryId: String): Boolean =
        isHidden(hidden.value.orEmpty(), connectionId, libraryId)

    fun isHidden(entries: Set<String>, connectionId: String, libraryId: String): Boolean =
        entry(connectionId, libraryId) in entries || entry(connectionId, "$connectionId:$libraryId") in entries

    suspend fun setHidden(isHidden: Boolean, connectionId: String, libraryId: String) {
        context.libraryVisibilityDataStore.edit { prefs ->
            val current = prefs[key]?.toMutableSet() ?: mutableSetOf()
            if (isHidden) current.add(entry(connectionId, libraryId)) else current.remove(entry(connectionId, libraryId))
            prefs[key] = current
        }
        refreshEvents.notifyConnectionsChanged()
    }

    private fun entry(connectionId: String, libraryId: String) = "$connectionId|$libraryId"
}
