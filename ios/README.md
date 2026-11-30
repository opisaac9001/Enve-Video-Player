# Enve Video Player for iOS

A native video player for Plex, Jellyfin, Emby, Silo, local files, WebDAV, TorBox, and Premiumize. Browse libraries, resume movies and episodes, and download videos for offline playback. The repository includes iPhone/iPad, Apple TV, and WidgetKit targets.

## Build

Use a Mac with Xcode 26.4 or newer, its iOS Simulator runtime, and XcodeGen. The minimum deployment target is iOS 17.0. Run from this directory:

```sh
./ci_scripts/ci_post_clone.sh
xcodegen generate
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlex \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData build
```

The setup script downloads checksum-pinned MobileVLCKit and TVVLCKit frameworks from VideoLAN and creates `Configs/Local.xcconfig` from the example if missing. Frameworks and local settings are ignored. No sibling app checkout is required. Use `xcodebuild -showdestinations -project EnvePlex.xcodeproj -scheme EnvePlex` to find an installed simulator.

For physical devices, set your own `DEVELOPMENT_TEAM` in `Configs/Local.xcconfig`. Configure bundle identifiers and App Group entitlements for your developer account; keep the app and widget group identifiers consistent. The committed identifiers preserve existing Enve installs.

## Verify

```sh
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlex \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData -parallel-testing-enabled NO test
xcodebuild -project EnvePlex.xcodeproj -scheme SiloTests \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData -parallel-testing-enabled NO test
./scripts/check-public-source
```

Silo live tests require an isolated test server and credentials supplied through environment variables; they skip when unavailable. `Tests/iOS/run-player-controls.sh <simulator-udid>` exercises both production player engines with a generated video fixture and requires ffmpeg. Download and tvOS fixtures are under `Tests/`.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the complete verification workflow and [ARCHITECTURE.md](ARCHITECTURE.md) for source ownership.

## Structure

- `EnvePlex/Core`: shared state, storage, networking, and provider contracts.
- `EnvePlex/Providers`: backend authentication, catalogs, playback, and progress.
- `EnvePlex/Imagine`: SwiftUI screens and player controls.
- `EnvePlex/ViewModels`: feature state.
- `EnvePlex-tvOS`, `EnvePlexWidgets`: companion targets.

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Provider names and logos belong to their respective owners; this app is an independent client.

Original source: [AGPL-3.0-only](LICENSE.md). Third-party materials retain their own terms.

See [verification and remaining coverage](docs/source-release-verification.md) before preparing a release.
