package com.enve.video.providers.plex

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.security.CredentialVault
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class PlexActiveProfile(
    val id: Long?,
    val name: String,
    val thumb: String?,
)

@Singleton
class PlexProfileSwitcher @Inject constructor(
    private val service: PlexService,
    private val authStore: PlexAuthStore,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
) {
    private val _activeProfile = MutableStateFlow(storedProfile())
    val activeProfile: StateFlow<PlexActiveProfile?> = _activeProfile.asStateFlow()

    private fun storedProfile(): PlexActiveProfile? {
        val name = authStore.activeProfileName ?: authStore.accountName ?: return null
        return PlexActiveProfile(authStore.activeProfileId, name, authStore.activeProfileThumb)
    }

    suspend fun adoptSignIn(token: String) {
        vault.plexOwnerToken = token
        vault.plexAccountToken = token
        val account = service.fetchAccount(token)
        authStore.signedInAccountId = account?.id
        authStore.signedInAccountUuid = account?.uuid
        authStore.ownerHomeUserId = null
        authStore.accountName = account?.title ?: authStore.accountName
        applyProfile(account?.id, account?.title ?: authStore.accountName, account?.thumb)
    }

    suspend fun homeUsers(): Result<List<PlexHomeUser>> {
        val owner = ownerToken().getOrElse { return Result.failure(it) }
        if (authStore.signedInAccountUuid == null) {
            service.fetchAccount(owner)?.let {
                authStore.signedInAccountId = it.id
                authStore.signedInAccountUuid = it.uuid
            }
        }
        return service.getHomeUsers(owner).onSuccess { users ->
            val ownerUser = users.firstOrNull {
                it.id == authStore.signedInAccountId ||
                    (authStore.signedInAccountUuid != null && it.uuid == authStore.signedInAccountUuid)
            }
            if (ownerUser != null) {
                authStore.ownerHomeUserId = ownerUser.id
                val active = _activeProfile.value
                if (
                    vault.plexAccountToken == owner &&
                    (active?.id == null || active.id == authStore.signedInAccountId)
                ) {
                    applyProfile(ownerUser.id, ownerUser.title, ownerUser.thumb)
                }
            }
        }
    }

    suspend fun switchTo(user: PlexHomeUser, pin: String?): Result<Unit> {
        val owner = ownerToken().getOrElse { return Result.failure(it) }
        // A protected owner must still authenticate through Plex's switch endpoint.
        val tokenResult = if (user.id == authStore.ownerHomeUserId && !user.protected) {
            Result.success(owner)
        } else {
            service.switchHomeUser(owner, user.id, pin)
        }
        val profileToken = tokenResult.getOrElse { return Result.failure(it) }

        val previousToken = vault.plexAccountToken
        val previousName = authStore.accountName
        val previousProfile = _activeProfile.value

        vault.plexAccountToken = profileToken
        val account = service.fetchAccount(profileToken)
        authStore.accountName = account?.title ?: user.title
        applyProfile(user.id, account?.title ?: user.title, user.thumb ?: account?.thumb)

        return rebuildConnections(profileToken).onFailure {
            vault.plexAccountToken = previousToken
            authStore.accountName = previousName
            applyProfile(previousProfile?.id, previousProfile?.name, previousProfile?.thumb)
        }
    }

    suspend fun rebuildConnections(profileToken: String): Result<Unit> {
        return runCatching {
            val servers = service.resolveAllServers(profileToken).getOrThrow()
            if (servers.isEmpty()) error("No Plex servers are reachable for this profile.")

            val previousConnections = connectionStore.awaitLoaded().filter { it.type == ConnectionType.PLEX }
            val previousTokens = previousConnections.associate { it.id to vault.token(it.id) }
            val previousServerUrl = authStore.activeServerUrl
            val entries = servers.map { server ->
                val id = server.machineIdentifier?.let {
                    connectionStore.existingPlexConnectionID(it) ?: authStore.connectionId(it)
                }
                    ?: UUID.randomUUID().toString()
                ServerConnection(
                    id = id,
                    name = server.name ?: "Plex Server",
                    url = server.url,
                    type = ConnectionType.PLEX,
                    username = authStore.accountName,
                    userId = server.machineIdentifier,
                ) to server.accessToken
            }
            try {
                entries.forEach { (connection, serverToken) ->
                    vault.setToken(connection.id, serverToken)
                    registry.invalidate(connection.id)
                    connection.userId?.let { authStore.saveConnectionId(it, connection.id) }
                }
                authStore.activeServerUrl = entries.first().first.url
                connectionStore.replacePlexConnections(entries.map { it.first })
            } catch (error: Throwable) {
                entries.forEach { (connection, _) ->
                    vault.setToken(connection.id, previousTokens[connection.id])
                    registry.invalidate(connection.id)
                }
                authStore.activeServerUrl = previousServerUrl
                throw error
            }
            val activeIds = entries.mapTo(mutableSetOf()) { it.first.id }
            previousConnections.filterNot { it.id in activeIds }.forEach {
                vault.setToken(it.id, null)
                registry.invalidate(it.id)
            }
        }
    }

    fun clear() {
        applyProfile(null, null, null)
    }

    private suspend fun ownerToken(): Result<String> {
        vault.plexOwnerToken?.let { return Result.success(it) }
        val candidate = vault.plexAccountToken
            ?: return Result.failure(IllegalStateException("Not signed in."))
        val account = service.fetchAccount(candidate)
            ?: return Result.failure(ownerReconnectError())
        val users = service.getHomeUsers(candidate).getOrElse {
            return Result.failure(ownerReconnectError())
        }
        val accountUser = users.firstOrNull {
            it.id == account.id || (account.uuid != null && it.uuid == account.uuid)
        }
        if (accountUser?.admin != true) return Result.failure(ownerReconnectError())

        vault.plexOwnerToken = candidate
        authStore.signedInAccountId = account.id
        authStore.signedInAccountUuid = account.uuid
        authStore.ownerHomeUserId = accountUser.id
        return Result.success(candidate)
    }

    private fun ownerReconnectError() =
        IllegalStateException("Sign out and reconnect Plex to restore owner access.")

    private fun applyProfile(id: Long?, name: String?, thumb: String?) {
        authStore.activeProfileId = id
        authStore.activeProfileName = name
        authStore.activeProfileThumb = thumb
        _activeProfile.value = if (name == null) null else PlexActiveProfile(id, name, thumb)
    }
}
