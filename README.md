<p align="center">
  <img src="./assets/enve-video-player.svg" alt="Enve Video Player" width="180">
</p>

<h1 align="center">Enve Video Player</h1>

<p align="center">Native iOS and Android video players for your files and self-hosted libraries.</p>

<p align="center">
  <a href="./ios/"><img src="https://img.shields.io/badge/iOS-17%2B-F5921A?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 17 and newer"></a>
  <a href="./android/"><img src="https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android 8.0 and newer"></a>
  <a href="https://github.com/opisaac9001/Enve-Video-Player/actions/workflows/ios.yml"><img src="https://img.shields.io/github/actions/workflow/status/opisaac9001/Enve-Video-Player/ios.yml?branch=main&style=for-the-badge&label=iOS" alt="iOS CI status"></a>
  <a href="https://github.com/opisaac9001/Enve-Video-Player/actions/workflows/android.yml"><img src="https://img.shields.io/github/actions/workflow/status/opisaac9001/Enve-Video-Player/android.yml?branch=main&style=for-the-badge&label=Android" alt="Android CI status"></a>
  <a href="https://github.com/opisaac9001/Enve-Video-Player/issues"><img src="https://img.shields.io/github/issues/opisaac9001/Enve-Video-Player?style=for-the-badge&color=F5921A" alt="Open issues"></a>
  <a href="https://github.com/opisaac9001/Enve-Video-Player/discussions"><img src="https://img.shields.io/badge/GitHub-Discussions-24292F?style=for-the-badge&logo=github" alt="GitHub Discussions"></a>
  <a href="https://discord.gg/Hw4nmXRehb"><img src="https://img.shields.io/badge/Discord-community-5865F2?style=for-the-badge&logo=discord&logoColor=white" alt="Join the Discord community"></a>
  <a href="./LICENSE.md"><img src="https://img.shields.io/badge/license-AGPL--3.0--only-663399?style=for-the-badge" alt="AGPL-3.0-only license"></a>
</p>

Enve Video Player brings movies and TV series from Plex, Jellyfin, Emby, Silo, local files, WebDAV, TorBox, and Premiumize into one app. Browse your libraries, resume playback, choose audio and subtitles, and keep videos available offline.

This repository contains both native apps: Swift under [`ios/`](ios/) and Kotlin/Compose under [`android/`](android/). The Apple project also includes iPad, Apple TV, and widget targets. Public updates are reviewed source snapshots; private development history is not included.

## What it does

| Feature | Behavior |
| --- | --- |
| Libraries | Browse, search, and filter multiple connected sources. |
| Playback | Resume movies and episodes with audio/subtitle selection, chapters, seeking, and playback controls. |
| Offline viewing | Download supported items and resume interrupted transfers. |
| Files | Play local videos and browse supported network and cloud folders. |
| Platform integration | AirPlay on Apple platforms; picture-in-picture, casting, and a continue-watching widget on Android. Availability depends on the provider and playback path. |

See [verification and remaining coverage](docs/verification.md) before preparing a release. Signed Android APKs are available below; App Store and Play Store packages are distributed separately.

## Download for Android

[Download Enve Video Player 1.0 (build 11) APK](https://github.com/opisaac9001/Enve-Video-Player/releases/download/android-v1.0-build11/Enve-Video-Player-1.0-build11.apk) · [Release notes and checksums](https://github.com/opisaac9001/Enve-Video-Player/releases/tag/android-v1.0-build11)

This initial preview supports Android 8.0 and newer. Open the APK on your device and allow installation from your browser or file manager when Android asks. GitHub APKs use a different signing certificate from Google Play builds and cannot update a Play installation directly. See [installation, signing, and source details](docs/android-apk.md).

## Screenshots

Native iOS and Android screens using a synthetic demonstration library. The sample titles and artwork are demonstration media, not a bundled catalog.

### iOS

<p align="center">
  <img src="./screenshots/ios/home.png" alt="iOS home screen with a demonstration library" width="250">
  <img src="./screenshots/ios/library.png" alt="iOS movie library" width="250">
  <img src="./screenshots/ios/details.png" alt="iOS movie details" width="250">
</p>

### Android

<p align="center">
  <img src="./screenshots/android/home.png" alt="Android home screen with a demonstration library" width="250">
  <img src="./screenshots/android/library.png" alt="Android movie library" width="250">
  <img src="./screenshots/android/details.png" alt="Android movie details" width="250">
</p>

## Supported sources

| Source type | Providers |
| --- | --- |
| Media servers | Plex, Jellyfin, Emby, Silo |
| Files and network folders | Local files, WebDAV |
| Cloud services | TorBox, Premiumize |

Provider capabilities differ. Playback formats, downloads, tracks, and progress synchronization depend on the source, server configuration, and platform. Bring your own files or connect an existing service account; Enve does not supply a video catalog.

## Build from source

```sh
git clone https://github.com/opisaac9001/Enve-Video-Player.git
cd Enve-Video-Player
```

| Platform | Source | Setup | Architecture |
| --- | --- | --- | --- |
| iOS, iPadOS, tvOS, widgets | [`ios/`](ios/) | [iOS development](ios/DEVELOPMENT.md) | [iOS architecture](ios/ARCHITECTURE.md) |
| Android | [`android/`](android/) | [Android development](android/DEVELOPMENT.md) | [Android architecture](android/ARCHITECTURE.md) |

### Apple platforms

Use an Apple-silicon Mac, Xcode 26.4 or newer, XcodeGen, and an installed iOS Simulator runtime.

```sh
cd ios
./ci_scripts/ci_post_clone.sh
xcodegen generate
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlex \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData build
```

The minimum iOS version is 17.0. Setup downloads checksum-pinned VLC frameworks. Device signing uses your own Apple development team and local configuration; see the platform guide for bundle identifiers and App Groups.

### Android

Use Android Studio, JDK 21, and Android SDK 36.1. Android 8.0 (API 26) is the minimum supported version.

```sh
cd android
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug
```

Release builds are unsigned without your own ignored signing configuration. Google Play purchases require a Play test environment.

## Contributing and support

Read [CONTRIBUTING.md](CONTRIBUTING.md) before proposing a change. Use [the issue templates](https://github.com/opisaac9001/Enve-Video-Player/issues/new/choose) for reproducible bugs and focused feature requests. Use [Discussions](https://github.com/opisaac9001/Enve-Video-Player/discussions) for questions and early ideas. Setup help also belongs in [Enve Support](https://github.com/opisaac9001/Enve-Support) or the [Discord community](https://discord.gg/Hw4nmXRehb). See [SUPPORT.md](SUPPORT.md) for reporting guidance and [SECURITY.md](SECURITY.md) for private vulnerability reports.

Contributor instructions live in [AGENTS.md](AGENTS.md), [CLAUDE.md](CLAUDE.md), and the platform guides. Source releases follow [the release process](docs/source-releases.md). Changes in this snapshot are listed in [CHANGELOG.md](CHANGELOG.md).

## Acknowledgements

The apps build on open-source playback and platform libraries:

| Project | Used for |
| --- | --- |
| [VideoLAN VLCKit](https://code.videolan.org/videolan/VLCKit) | VLC playback on Apple platforms |
| [AndroidX Media3](https://github.com/androidx/media) | Android playback |
| [Jellyfin AndroidX Media](https://github.com/jellyfin/jellyfin-androidx-media) | FFmpeg audio decoding on Android |

Thank you to their maintainers and the media-server communities that make independent clients possible. See the [Apple](ios/THIRD_PARTY_NOTICES.md) and [Android](android/THIRD_PARTY_NOTICES.md) dependency inventories for the full direct-dependency notices.

## License

Original source is licensed under [AGPL-3.0-only](LICENSE.md). Retain [NOTICE.md](NOTICE.md) and the applicable [third-party notices](THIRD_PARTY_NOTICES.md). Third-party libraries and service artwork retain their own terms. Enve is an independent client and is not affiliated with the supported services.
