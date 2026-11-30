package com.enve.video.ui.sources

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.di.ApplicationScope
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.FileBrowserProvider
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.emby.EmbyConnectService
import com.enve.video.providers.emby.EmbyDiscoveredServer
import com.enve.video.providers.emby.EmbyDiscoveryService
import com.enve.video.providers.emby.EmbyMediaProvider
import com.enve.video.providers.jellyfin.JellyfinMediaProvider
import com.enve.video.providers.premiumize.PremiumizeFileProvider
import com.enve.video.providers.silo.SiloAuthProvider
import com.enve.video.providers.silo.SiloError
import com.enve.video.providers.silo.SiloMediaProvider
import com.enve.video.providers.silo.SiloOAuth
import com.enve.video.providers.silo.SiloProfile
import com.enve.video.providers.webdav.WebDavFileProvider
import dagger.hilt.android.lifecycle.HiltViewModel
import java.net.URI
import java.util.UUID
import javax.inject.Inject
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class AddSourceUiState(
    val isSubmitting: Boolean = false,
    val isDiscovering: Boolean = false,
    val statusText: String? = null,
    val errorText: String? = null,
    val quickConnectCode: String? = null,
    // Emby API key resolved more than one user (id → display name).
    val userChoices: List<Pair<String, String>> = emptyList(),
    // Emby Connect returned more than one linked server (systemId → name).
    val serverChoices: List<Pair<String, String>> = emptyList(),
    val siloProfileChoices: List<SiloProfile> = emptyList(),
    val siloSignInProviders: List<SiloAuthProvider> = emptyList(),
    // A Silo single sign-on page the form must open in the system browser.
    val browserUrl: String? = null,
    val discoveredEmbyServers: List<EmbyDiscoveredServer> = emptyList(),
    val done: Boolean = false,
)

// Library-style sign-ins stage their connection (isConnected=false) because the
// provider writes the authenticated user back through ConnectionStore; the auth
// gate ignores unconnected sources. Everything else is verified before it's saved.
@HiltViewModel
class AddSourceViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val vault: CredentialVault,
    private val prefs: PreferencesManager,
    @ApplicationScope private val appScope: CoroutineScope,
) : ViewModel() {

    private val _state = MutableStateFlow(AddSourceUiState())
    val state: StateFlow<AddSourceUiState> = _state.asStateFlow()

    private val discoveryService = EmbyDiscoveryService()
    private val connectService = EmbyConnectService()

    private var attempt: Job? = null
    private var pendingEmbyConnection: ServerConnection? = null
    private var pendingConnectAuth: EmbyConnectService.ConnectAuth? = null
    private var pendingConnectServers: List<EmbyConnectService.ConnectServer> = emptyList()
    private var pendingSiloProvider: SiloMediaProvider? = null
    private var pendingSiloConnection: ServerConnection? = null

    private fun launchAttempt(block: suspend () -> Unit) {
        attempt?.cancel()
        attempt = viewModelScope.launch { block() }
    }

    fun connectWebDav(name: String, url: String, username: String, password: String) {
        if (url.isBlank()) { _state.value = AddSourceUiState(errorText = "Server URL is required."); return }
        launchAttempt {
            val normalized = if (url.startsWith("http")) url else "http://$url"
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(),
                name = name.ifBlank { "WebDAV" }, url = normalized,
                type = ConnectionType.WEBDAV, username = username.ifBlank { null },
            )
            saveFileSource(
                connection, password.ifBlank { null }, WebDavFileProvider(connection, vault),
                "Couldn't connect to the WebDAV server. Check the URL and credentials.",
            )
        }
    }

    // TorBox is WebDAV at a fixed hosted endpoint; email = username.
    fun connectTorBox(name: String, email: String, password: String) {
        if (email.isBlank() || password.isBlank()) { _state.value = AddSourceUiState(errorText = "Email and password are required."); return }
        launchAttempt {
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(), name = name.ifBlank { "TorBox" },
                url = "https://webdav.torbox.app", type = ConnectionType.TORBOX, username = email,
            )
            saveFileSource(
                connection, password, WebDavFileProvider(connection, vault),
                "Couldn't sign in to TorBox. Check your email and password.",
            )
        }
    }

    fun connectPremiumize(name: String, apiKey: String) {
        if (apiKey.isBlank()) { _state.value = AddSourceUiState(errorText = "API key is required."); return }
        launchAttempt {
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(), name = name.ifBlank { "Premiumize" },
                url = "https://www.premiumize.me", type = ConnectionType.PREMIUMIZE,
            )
            saveFileSource(
                connection, apiKey.trim(), PremiumizeFileProvider(connection, vault),
                "Couldn't verify the Premiumize API key.",
            )
        }
    }

    // A successful root listing confirms the credentials; an empty root is still valid.
    // The provider reads its secret from the vault, so it's written first and
    // cleared unless the source is saved.
    private suspend fun saveFileSource(
        connection: ServerConnection,
        secret: String?,
        provider: FileBrowserProvider,
        failure: String,
    ) {
        _state.value = AddSourceUiState(isSubmitting = true, statusText = "Verifying…")
        secret?.let { vault.setToken(connection.id, it) }
        var saved = false
        try {
            provider.listRoot()
            withContext(NonCancellable) {
                connectionStore.add(connection)
                saved = true
            }
            _state.value = AddSourceUiState(done = true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            _state.value = AddSourceUiState(errorText = failure)
        } finally {
            if (!saved) vault.setToken(connection.id, null)
        }
    }

    fun discoverEmbyServers() {
        viewModelScope.launch {
            _state.value = _state.value.copy(isDiscovering = true, statusText = "Searching your network for Emby servers…", errorText = null)
            val servers = runCatching { discoveryService.discover() }.getOrDefault(emptyList())
            _state.value = _state.value.copy(
                isDiscovering = false,
                statusText = if (servers.isEmpty()) null else "Found ${servers.size} Emby server${if (servers.size == 1) "" else "s"}.",
                errorText = if (servers.isEmpty()) "No Emby servers found on this network." else null,
                discoveredEmbyServers = servers,
            )
        }
    }

    // An Emby API key is admin-scoped with no user context: verify it by listing
    // users, then act as the chosen profile. Saved only once a user is bound.
    fun connectEmbyApiKey(url: String, apiKey: String) {
        if (url.isBlank() || apiKey.isBlank()) { _state.value = AddSourceUiState(errorText = "Server URL and API key are required."); return }
        launchAttempt {
            _state.value = AddSourceUiState(isSubmitting = true, statusText = "Verifying API key…")
            val normalized = if (url.startsWith("http")) url else "http://$url"
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(), name = defaultName(ConnectionType.EMBY, normalized),
                url = normalized, type = ConnectionType.EMBY,
            )
            vault.setToken(connection.id, apiKey.trim())
            var keepToken = false
            try {
                val users = runCatching { EmbyMediaProvider(connection, vault, connectionStore, prefs).fetchUsers() }.getOrNull()
                when {
                    users.isNullOrEmpty() ->
                        _state.value = AddSourceUiState(errorText = "Couldn't verify the API key. Check the URL and key.")
                    users.size == 1 -> {
                        withContext(NonCancellable) {
                            connectionStore.add(connection.copy(userId = users.first().Id))
                            keepToken = true
                        }
                        _state.value = AddSourceUiState(done = true)
                    }
                    else -> {
                        pendingEmbyConnection = connection
                        keepToken = true
                        _state.value = AddSourceUiState(userChoices = users.map { it.Id to (it.Name ?: "User") })
                    }
                }
            } finally {
                if (!keepToken) vault.setToken(connection.id, null)
            }
        }
    }

    fun selectEmbyUser(userId: String) {
        val connection = pendingEmbyConnection ?: return
        pendingEmbyConnection = null
        launchAttempt {
            withContext(NonCancellable) { connectionStore.add(connection.copy(userId = userId)) }
            _state.value = AddSourceUiState(done = true)
        }
    }

    // Emby Connect: cloud sign-in → linked-server discovery → per-server token exchange.
    fun connectEmbyConnect(nameOrEmail: String, password: String) {
        if (nameOrEmail.isBlank() || password.isBlank()) { _state.value = AddSourceUiState(errorText = "Emby Connect username/email and password are required."); return }
        launchAttempt {
            _state.value = AddSourceUiState(isSubmitting = true, statusText = "Signing in to Emby Connect…")
            val auth = runCatching { connectService.authenticate(nameOrEmail.trim(), password) }.getOrNull()
            if (auth == null) {
                _state.value = AddSourceUiState(errorText = "Couldn't sign in to Emby Connect. Check your username/email and password.")
                return@launchAttempt
            }
            val servers = runCatching { connectService.servers(auth) }.getOrDefault(emptyList())
            if (servers.isEmpty()) {
                _state.value = AddSourceUiState(errorText = "No Emby servers are linked to this Connect account. The server admin must link your account first.")
                return@launchAttempt
            }
            pendingConnectAuth = auth
            pendingConnectServers = servers
            if (servers.size == 1) finishConnectServer(servers.first())
            else _state.value = AddSourceUiState(serverChoices = servers.map { it.systemId to it.name })
        }
    }

    fun selectConnectServer(systemId: String) {
        val server = pendingConnectServers.firstOrNull { it.systemId == systemId } ?: return
        launchAttempt { finishConnectServer(server) }
    }

    private suspend fun finishConnectServer(server: EmbyConnectService.ConnectServer) {
        val auth = pendingConnectAuth ?: return
        _state.value = AddSourceUiState(isSubmitting = true, statusText = "Connecting to ${server.name}…")
        val connId = UUID.randomUUID().toString()
        val exchange = runCatching { connectService.exchange(server, auth.connectUserId, connId) }.getOrNull()
        if (exchange == null) {
            _state.value = AddSourceUiState(errorText = "Couldn't reach ${server.name}. Make sure remote access is enabled, or add it by URL.")
            return
        }
        val connection = ServerConnection(
            id = connId, name = server.name, url = exchange.serverUrl, type = ConnectionType.EMBY,
            userId = exchange.localUserId,
            providerData = mapOf("connectUserId" to auth.connectUserId),
        )
        withContext(NonCancellable) {
            vault.setToken(connId, exchange.accessToken)
            connectionStore.add(connection)
        }
        _state.value = AddSourceUiState(done = true)
    }

    // Local persists the SAF tree URI as its url.
    fun connectLocal(treeUri: String, name: String) {
        viewModelScope.launch {
            connectionStore.add(ServerConnection(
                id = UUID.randomUUID().toString(),
                name = name.ifBlank { "Local Storage" }, url = treeUri,
                type = ConnectionType.LOCAL,
            ))
            _state.value = AddSourceUiState(done = true)
        }
    }

    fun connect(type: ConnectionType, name: String, url: String, username: String, password: String) {
        if (url.isBlank()) {
            _state.value = AddSourceUiState(errorText = "Server URL is required.")
            return
        }
        launchAttempt {
            _state.value = AddSourceUiState(isSubmitting = true)
            val normalizedUrl = if (url.startsWith("http")) url else "http://$url"
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(),
                name = name.ifBlank { defaultName(type, normalizedUrl) },
                url = normalizedUrl,
                type = type,
                username = username.ifBlank { null },
                isConnected = false,
            )
            staged(connection) {
                when (type) {
                    ConnectionType.SILO -> connectSilo(connection, username, password)
                    ConnectionType.JELLYFIN, ConnectionType.EMBY -> {
                        val provider = if (type == ConnectionType.EMBY) {
                            EmbyMediaProvider(connection, vault, connectionStore, prefs)
                        } else {
                            JellyfinMediaProvider(connection, vault, connectionStore, prefs)
                        }
                        val ok = runCatching { provider.authenticate(username, password) }.isSuccess
                        _state.value = if (ok) {
                            AddSourceUiState(done = true)
                        } else {
                            AddSourceUiState(errorText = "Sign-in failed. Check the URL and credentials.")
                        }
                        ok
                    }
                    else -> {
                        _state.value = AddSourceUiState(errorText = "Unsupported source type.")
                        false
                    }
                }
            }
        }
    }

    // Silo login is two-phase: password auth, then a profile choice. A single
    // PIN-less profile binds immediately; otherwise the form shows the profiles
    // and calls selectSiloProfile, keeping the staged source until then.
    private suspend fun connectSilo(connection: ServerConnection, username: String, password: String): Boolean {
        val provider = SiloMediaProvider(connection, vault, connectionStore, prefs)
        val profiles = try {
            provider.authenticate(username, password)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            _state.value = AddSourceUiState(errorText = siloMessage(e))
            return false
        }
        return chooseSiloProfile(provider, connection, profiles)
    }

    private suspend fun chooseSiloProfile(provider: SiloMediaProvider, connection: ServerConnection, profiles: List<SiloProfile>): Boolean {
        val only = profiles.singleOrNull()
        if (only != null && !only.hasPIN) {
            return try {
                provider.selectProfile(only, null)
                _state.value = AddSourceUiState(done = true)
                true
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.value = AddSourceUiState(errorText = siloMessage(e))
                false
            }
        }
        pendingSiloProvider = provider
        pendingSiloConnection = connection
        _state.value = AddSourceUiState(siloProfileChoices = profiles)
        return true
    }

    // Silo single sign-on: the provider page runs in the system browser and
    // returns to the server's fixed app redirect, which is checked before redeeming.
    fun startSiloSignIn(url: String) {
        if (url.isBlank()) { _state.value = AddSourceUiState(errorText = "Server URL is required."); return }
        launchAttempt {
            _state.value = AddSourceUiState(isSubmitting = true, statusText = "Finding sign-in providers…")
            val normalized = if (url.startsWith("http")) url else "http://$url"
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(), name = defaultName(ConnectionType.SILO, normalized),
                url = normalized, type = ConnectionType.SILO, isConnected = false,
            )
            staged(connection) {
                val provider = SiloMediaProvider(connection, vault, connectionStore, prefs)
                val providers = try {
                    provider.nativeSignInProviders()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    _state.value = AddSourceUiState(errorText = siloMessage(e))
                    return@staged false
                }
                when (providers.size) {
                    0 -> {
                        _state.value = AddSourceUiState(errorText = SiloError.NoNativeSignInProvider.message)
                        false
                    }
                    1 -> runSiloSignIn(provider, connection, providers.first())
                    else -> {
                        pendingSiloProvider = provider
                        pendingSiloConnection = connection
                        _state.value = AddSourceUiState(siloSignInProviders = providers)
                        true
                    }
                }
            }
        }
    }

    fun selectSiloSignInProvider(id: String) {
        val provider = pendingSiloProvider ?: return
        val connection = pendingSiloConnection ?: return
        val choice = _state.value.siloSignInProviders.firstOrNull { it.id == id } ?: return
        launchAttempt {
            if (!runSiloSignIn(provider, connection, choice)) {
                pendingSiloProvider = null
                pendingSiloConnection = null
                dropIfUnconnected(connection.id)
            }
        }
    }

    fun browserLaunched() {
        _state.value = _state.value.copy(browserUrl = null)
    }

    private suspend fun runSiloSignIn(provider: SiloMediaProvider, connection: ServerConnection, choice: SiloAuthProvider): Boolean = try {
        val (pending, browserUrl) = provider.beginNativeSignIn(choice)
        _state.value = AddSourceUiState(isSubmitting = true, statusText = "Continue signing in with ${choice.displayName} in your browser…", browserUrl = browserUrl)
        val callback = SiloOAuth.awaitCallback(SSO_TIMEOUT_MS)
        _state.value = AddSourceUiState(isSubmitting = true, statusText = "Signing in…")
        chooseSiloProfile(provider, connection, provider.completeNativeSignIn(pending, callback))
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        _state.value = AddSourceUiState(errorText = siloMessage(e))
        false
    }

    fun selectSiloProfile(profile: SiloProfile, pin: String?) {
        val provider = pendingSiloProvider ?: return
        launchAttempt {
            _state.value = _state.value.copy(isSubmitting = true, errorText = null)
            runCatching { provider.selectProfile(profile, pin) }.fold(
                onSuccess = {
                    pendingSiloProvider = null
                    pendingSiloConnection = null
                    _state.value = AddSourceUiState(done = true)
                },
                onFailure = { e ->
                    if (e is CancellationException) throw e
                    _state.value = _state.value.copy(
                        isSubmitting = false,
                        errorText = (e as? SiloError)?.message ?: "Couldn't select that profile.",
                    )
                },
            )
        }
    }

    // Jellyfin Quick Connect: get a code, show it, and poll until the user
    // approves on a signed-in device.
    fun startQuickConnect(url: String) {
        if (url.isBlank()) { _state.value = AddSourceUiState(errorText = "Server URL is required."); return }
        launchAttempt {
            _state.value = AddSourceUiState(isSubmitting = true, statusText = "Generating code…")
            val normalized = if (url.startsWith("http")) url else "http://$url"
            val connection = ServerConnection(
                id = UUID.randomUUID().toString(), name = defaultName(ConnectionType.JELLYFIN, normalized),
                url = normalized, type = ConnectionType.JELLYFIN, isConnected = false,
            )
            staged(connection) {
                val provider = JellyfinMediaProvider(connection, vault, connectionStore, prefs)
                val pair = provider.startQuickConnect()
                if (pair == null) {
                    _state.value = AddSourceUiState(errorText = "Couldn't start Quick Connect. Check the URL.")
                    return@staged false
                }
                _state.value = AddSourceUiState(quickConnectCode = pair.first, statusText = "Enter this code on a signed-in Jellyfin device.")
                val ok = provider.pollQuickConnect(pair.second)
                _state.value = if (ok) {
                    AddSourceUiState(done = true)
                } else {
                    AddSourceUiState(errorText = "Quick Connect timed out.")
                }
                ok
            }
        }
    }

    // Abandons the in-flight attempt (the form went away) and drops anything it staged.
    fun cancelPending() {
        attempt?.cancel()
        attempt = null
        pendingSiloConnection?.let { dropIfUnconnected(it.id) }
        pendingEmbyConnection?.let { vault.setToken(it.id, null) }
        pendingSiloProvider = null
        pendingSiloConnection = null
        pendingEmbyConnection = null
        pendingConnectAuth = null
        pendingConnectServers = emptyList()
        _state.value = AddSourceUiState()
    }

    override fun onCleared() = cancelPending()

    // block returns true once the source is connected (or parked on a Silo profile choice).
    private suspend fun staged(connection: ServerConnection, block: suspend () -> Boolean) {
        var kept = false
        try {
            withContext(NonCancellable) { connectionStore.add(connection) }
            kept = block()
        } finally {
            if (!kept) dropIfUnconnected(connection.id)
        }
    }

    // App scope so the drop still lands when the attempt was cancelled or the
    // ViewModel cleared. Re-checks isConnected in case a cancelled sign-in had
    // already succeeded.
    private fun dropIfUnconnected(connectionId: String) {
        appScope.launch {
            if (!connectionStore.removeUnconnected(connectionId)) return@launch
            vault.setToken(connectionId, null)
            vault.setRefreshToken(connectionId, null)
            vault.setProfileToken(connectionId, null)
        }
    }

    // iOS SourceConnector.defaultName — "Jellyfin — 192.168.1.10" keeps two
    // servers of the same type distinguishable in chips and "Play from".
    private fun defaultName(type: ConnectionType, url: String): String =
        "${type.displayName} — ${runCatching { URI(url).host }.getOrNull() ?: url}"

    fun clearError() { _state.value = _state.value.copy(errorText = null) }

    private fun siloMessage(e: Exception): String =
        (e as? SiloError)?.message ?: "Couldn't reach the Silo server. Check the URL and try again."

    private companion object {
        const val SSO_TIMEOUT_MS = 10 * 60_000L
    }
}
