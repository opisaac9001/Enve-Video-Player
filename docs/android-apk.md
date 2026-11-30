# Android APK releases

The first GitHub APK is version **1.0 (11)**, tagged `android-v1.0-build11`. It is a preview release built from the published Android source with release optimization enabled. The app ID is `com.enve.video`; Android 8.0 (API 26) or newer is required. One universal APK includes arm64-v8a, armeabi-v7a, x86, and x86_64 libraries.

## Install and update

Download the APK from the [release page](https://github.com/opisaac9001/Enve-Video-Player/releases/tag/android-v1.0-build11), open it on your Android device, and allow installation from the app you used to open it. Future GitHub releases signed with the same key can update this installation while preserving app data.

The GitHub APK uses the existing developer release key. Google Play uses a different app-signing certificate, so this APK cannot update a Play-installed copy directly. Keep the Play version if you need its existing local data. Uninstalling it to switch distribution channels removes app data and downloads. The debug app (`com.enve.video.debug`) remains separate.

Google Play Tip Jar purchases require a Play-distributed build. This APK does not establish billing or Cast compatibility on every device.

Signing certificate SHA-256:

```text
971a206672209698a08ea5fa0ae8b280c35b57a76918975427528e1b0f3f7607
```

## Verify the download

Download `SHA256SUMS.txt` alongside the assets. On macOS, run `shasum -a 256 -c SHA256SUMS.txt`; on Linux, use `sha256sum -c SHA256SUMS.txt`. Download all listed files to check the complete set, or compare the APK's hash with its line in the checksum file.

Android build tools can verify the APK's signing certificate with `apksigner verify --verbose --print-certs Enve-Video-Player-1.0-build11.apk`.

## Source and notices

Each release includes:

- The signed APK and SHA-256 checksums.
- `Enve-Video-Player-1.0-build11-source.tar.gz`: tracked source from the release tag, without signing files, private history, or build output.
- `Decoder-1.5.0+1-source.tar.gz`: Jellyfin's decoder build scripts, AndroidX Media, and FFmpeg source at the exact upstream revisions pinned by decoder version 1.5.0+1. `SOURCES.md` inside the archive records provenance and build instructions.
- `Third-Party-Notices.zip`: app notices, dependency license material, upstream POM metadata, and the resolved runtime artifact inventory with checksums.

The app source can be built using [the Android development guide](../android/DEVELOPMENT.md). Use your own signing key for personal builds. No release signing credentials are included in these archives.

## Verification for build 11

The signed release build passed `:app:assembleRelease`, APK signature verification, and ZIP alignment checks. The exact APK installed and cold-launched on an Android emulator; onboarding and the source picker rendered, with no crash-buffer entries. The Play installation on the physical Pixel was preserved because its certificate differs.

The unchanged app source previously passed 100 Android unit tests, debug/release builds, lint, and GitHub CI. See [the source verification report](verification.md) for remaining live-provider and physical-device coverage. This packaging pass did not repeat every playback/provider workflow.
