# Android development

Use Android Studio, JDK 21, and Android SDK 36.1. Set `JAVA_HOME` and `ANDROID_HOME`, or use Android Studio's ignored `local.properties`. The minimum Android version is API 26.

Run from `android/` in the combined repository:

```sh
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug
adb devices
adb -s <device-serial> install -r app/build/outputs/apk/debug/app-debug.apk
adb -s <device-serial> shell am start -n com.enve.video.debug/com.enve.video.MainActivity
./scripts/check-public-source
```

Always choose a specific device when more than one is connected. Verify launch and affected workflows, then inspect logs for crashes without publishing credentials or private URLs.

## Release builds

```sh
./gradlew :app:assembleRelease
```

Without `keystore.properties`, this produces an unsigned release APK. Configure your own ignored signing file as described in [README.md](README.md) when preparing a signed release. Never commit keystores or passwords. Production and debug IDs remain separate so a debug install does not replace the release app.

Tip Jar verification requires Google Play product configuration and a Play-distributed test build. Cast testing requires a compatible receiver and network; unit tests do not establish receiver compatibility.

## Verification expectations

Use synthetic accounts and media. Exercise start, pause, seek, resume, track changes, downloads, interrupted transfers, and failure recovery when affected. Preserve the existing lint baseline and report new warnings. Run the full unit suite for changes to provider state, persistence, or session ownership.

Read [ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) before modifying transport, credentials, or decoder dependencies.
