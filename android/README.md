# Enve Video Player for Android

A Kotlin and Jetpack Compose video player for Plex, Jellyfin, Emby, Silo, local folders, WebDAV, TorBox, and Premiumize. Includes merged libraries, playback progress, offline downloads, picture-in-picture, casting, and a continue-watching widget.

## Build

Install Android Studio, its bundled JDK, and the Android SDK required by `app/build.gradle.kts` (API 36.1). Set `JAVA_HOME` to the JDK and `ANDROID_HOME` to the SDK, or let Android Studio create the ignored `local.properties`. Android 8.0 (API 26) is the minimum supported version.

```sh
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug
adb -s <device-serial> install -r app/build/outputs/apk/debug/app-debug.apk
adb -s <device-serial> shell am start -n com.enve.video.debug/com.enve.video.MainActivity
./scripts/check-public-source
```

Debug builds use the standard local debug key. Release signing is optional for source builds; to sign your own release, create the ignored `keystore.properties`:

```properties
storeFile=/path/to/your-upload-key.jks
storePassword=your-local-password
keyAlias=your-key-alias
keyPassword=your-local-password
```

Never commit that file or a signing key. Tip Jar purchases require Google Play product configuration and a Play-distributed build; sideloaded builds do not provide a billing verification environment.

See [DEVELOPMENT.md](DEVELOPMENT.md) for the complete verification workflow and [ARCHITECTURE.md](ARCHITECTURE.md) for source ownership.

## Structure

The single `app` module uses `core` for shared state and provider contracts, `providers` for backend integrations, and `ui` for feature state and Compose screens. Media3 ExoPlayer handles playback, with the Jellyfin FFmpeg audio decoder. Credentials live in `CredentialVault`; preferences and connection metadata use DataStore.

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Provider names and logos belong to their respective owners; this app is an independent client.

Original source: [AGPL-3.0-only](LICENSE.md). Third-party materials retain their own terms.

See [verification and remaining coverage](docs/source-release-verification.md) before preparing a release.
