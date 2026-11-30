# Android architecture

The app uses one Android module. `MainActivity` hosts Compose navigation and the Marquee UI. Feature ViewModels own screen state; shared models and services live under `core/`, backend code under `providers/`, and preferences under `data/prefs/`.

## Providers and credentials

`MediaProvider` covers library-style sources; `FileBrowserProvider` covers folder catalogs. Registries construct connection-scoped providers. Keep provider names and shared contracts aligned with the Apple app while using Kotlin coroutines and Flow.

`ConnectionStore` persists non-secret source metadata through DataStore. `CredentialVault` owns secrets in encrypted preferences. Exclude credential and widget state from backups where required; use synthetic values in tests and never log signed URLs.

## Playback and downloads

`EnvePlayer` constructs the Media3 player and uses the app's media-server HTTP client. FFmpeg handles audio codecs unavailable through platform decoders. Player screens share playback preferences, custom controls, notification integration, and picture-in-picture support.

`VideoPlayerViewModel` owns playback requests, progress, and recovery. Session cleanup must target the session that is ending, even if another playback has replaced it. File progress and metadata are connection-scoped; stable Premiumize file IDs retain their legacy record keys across URL rotation.

`DownloadManager` owns each transfer through its transfer ID. Download records, partial files, authentication reconstruction, and final commits must retain that ownership across cancellation and retries.

## UI and compatibility

The Marquee palette, typography, and components live under `ui/marquee/`. The floating navigation dock publishes its inset through composition locals. Keep application IDs and stored preference keys stable for existing installs.

Support for user-selected HTTP and self-signed servers is intentional. Tokens in playback/image URLs remain necessary for some integrations. Refer to [DEVELOPMENT.md](DEVELOPMENT.md) for build and device verification.
