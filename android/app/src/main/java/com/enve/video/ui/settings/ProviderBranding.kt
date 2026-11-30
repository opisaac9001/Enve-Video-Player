package com.enve.video.ui.settings

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.Dns
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Tv
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import com.enve.video.R
import com.enve.video.core.model.ConnectionType

val ConnectionType.brandColor: Color
    get() = when (this) {
        ConnectionType.PLEX -> Color(0xFFF5921A)
        ConnectionType.SILO -> Color(0xFF2E9EB8)
        ConnectionType.JELLYFIN -> Color(0xFF785CC7)
        ConnectionType.EMBY -> Color(0xFF52B55C)
        ConnectionType.WEBDAV -> Color(0xFF4DA3C7)
        ConnectionType.TORBOX -> Color(0xFF338CF2)
        ConnectionType.PREMIUMIZE -> Color(0xFFE62E2E)
        ConnectionType.LOCAL -> Color(0xFF408CF2)
    }

val ConnectionType.brandIcon: ImageVector
    get() = when (this) {
        ConnectionType.PLEX -> Icons.Filled.LiveTv
        ConnectionType.SILO -> Icons.Filled.Dns
        ConnectionType.JELLYFIN -> Icons.Filled.Movie
        ConnectionType.EMBY -> Icons.Filled.Tv
        ConnectionType.WEBDAV -> Icons.Filled.Public
        ConnectionType.TORBOX -> Icons.Filled.Inventory2
        ConnectionType.PREMIUMIZE -> Icons.Filled.Cloud
        ConnectionType.LOCAL -> Icons.Filled.Folder
    }

val ConnectionType.tileName: String
    get() = if (this == ConnectionType.LOCAL) "On This Device" else displayName

// Providers without a logo use a tinted brand icon.
val ConnectionType.brandLogoRes: Int?
    get() = when (this) {
        ConnectionType.PLEX -> R.drawable.logo_plex
        ConnectionType.SILO -> R.drawable.logo_silo
        ConnectionType.JELLYFIN -> R.drawable.logo_jellyfin
        ConnectionType.EMBY -> R.drawable.logo_emby
        ConnectionType.PREMIUMIZE -> R.drawable.logo_premiumize
        else -> null
    }

// Brand logo image at its native colors, or the brand-tinted symbol fallback.
@Composable
fun ProviderIcon(type: ConnectionType, size: Dp) {
    val logo = type.brandLogoRes
    if (logo != null) {
        Image(
            painter = painterResource(logo),
            contentDescription = null,
            contentScale = ContentScale.Fit,
            modifier = Modifier.size(size),
        )
    } else {
        Icon(type.brandIcon, contentDescription = null, tint = type.brandColor, modifier = Modifier.size(size))
    }
}
