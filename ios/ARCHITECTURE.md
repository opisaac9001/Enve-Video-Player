# Apple platform architecture

The SwiftUI app starts in `EnvePlex/App/EnvePlexApp.swift`. `Imagine/` contains the Marquee interface; `ViewModels/` owns feature state. Shared contracts, networking, credentials, downloads, and playback helpers live under `Core/`.

## Providers

`MediaProvider` exposes library browsing, metadata, playback, and progress. `FileBrowserProvider` exposes folder-style sources; `FileMediaProvider` adapts their catalog into the library views. `ProviderRegistry` resolves a provider for each connection and `MediaContext` retains ownership through navigation and playback.

Backend implementations live under `EnvePlex/Providers/<Name>/`. Keep endpoint details and authentication there. Connections persist non-secret metadata in UserDefaults; credentials belong in Keychain. Plex has account-level state in `PlexAuthStore` and per-source server metadata in `ConnectionStore`.

## Playback and persistence

`VideoPlayerViewModel` owns the active library playback and selected version/tracks. Providers prepare a playable source. AVKit and VLC hosts share the player chrome, progress callbacks, and recovery behavior. Local/file providers use local progress and metadata stores; Premiumize associates stable file IDs with legacy record keys so URL rotation does not rename current records.

Downloads and their resume state are separate from streamed playback. Preserve connection-scoped identities, existing storage keys, and cancellation ownership when changing these paths. Never persist unnecessary credentials in metadata or artwork caches.

## UI and companion targets

Marquee palette and layout values travel through the SwiftUI environment. Keep player sheets on the player's palette and tab content above the floating dock. Shared source also builds into `EnvePlex-tvOS`; widget models and artwork use the app group. Guard APIs newer than the deployment target.

HTTP, user-supplied self-signed media servers, and tokens on framework playback/image URLs are intentional compatibility boundaries. Signing identifiers and entitlements are release-sensitive. See [DEVELOPMENT.md](DEVELOPMENT.md) for verification.
