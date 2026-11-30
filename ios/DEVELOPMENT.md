# Apple platform development

Use an Apple-silicon Mac with Xcode 26.4 or newer and XcodeGen. iOS 17.0 is the deployment target. The project includes `EnvePlex`, `EnvePlexTV`, widgets, and focused test schemes.

## Setup and build

Run from `ios/` in the combined repository:

```sh
./ci_scripts/ci_post_clone.sh
xcodegen generate
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlex -showdestinations
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlex \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData build
```

Use an installed iPhone Air simulator or substitute its UDID. The setup script downloads checksum-pinned MobileVLCKit and TVVLCKit and creates the ignored `Configs/Local.xcconfig`. There is no dependency on a sibling application checkout.

For a device build, set your Apple `DEVELOPMENT_TEAM` in `Configs/Local.xcconfig`. Forks need their own bundle identifiers and registered App Groups, consistently configured across app and widget entitlements. Keep signing keys and provisioning profiles outside source control.

## Verify

```sh
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlex \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData -parallel-testing-enabled NO test
xcodebuild -project EnvePlex.xcodeproj -scheme SiloTests \
  -destination 'platform=iOS Simulator,name=iPhone Air' \
  -derivedDataPath .build/DerivedData -parallel-testing-enabled NO test
xcodebuild -project EnvePlex.xcodeproj -scheme EnvePlexTV \
  -destination 'generic/platform=tvOS Simulator' \
  -derivedDataPath .build/DerivedData build
./scripts/check-public-source
```

`Tests/iOS/run-player-controls.sh <simulator-udid>` runs an isolated production-player fixture with synthetic media; it requires ffmpeg. Silo live tests skip without isolated server credentials. Never use production credentials or private media as committed fixtures.

Install and exercise affected UI on a simulator. Provider changes need authentication, loading, playback, track changes, progress, and failure-recovery checks. Build tvOS when shared code changes. Record skipped checks and existing diagnostics accurately.

Read [ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) before changing provider or playback code.
