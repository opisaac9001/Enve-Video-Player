# Third-party notices

Versions are pinned in `app/build.gradle.kts`, `build.gradle.kts`, and `settings.gradle.kts`. Gradle downloads dependencies; their source and license terms remain with their respective projects.

| Component | Upstream / terms |
| --- | --- |
| AndroidX, Compose, Media3, Glance, Android security-crypto | [AndroidX](https://android.googlesource.com/platform/frameworks/support/+/androidx-main/LICENSE.txt), Apache-2.0 |
| Kotlin, coroutines, serialization | [JetBrains Kotlin](https://github.com/JetBrains/kotlin/blob/master/license/LICENSE.txt), Apache-2.0 |
| Dagger/Hilt | [Google Dagger](https://github.com/google/dagger/blob/master/LICENSE.txt), Apache-2.0 |
| OkHttp / Okio | [Square OkHttp](https://github.com/square/okhttp/blob/master/LICENSE.txt), Apache-2.0 |
| Coil | [Coil](https://github.com/coil-kt/coil/blob/main/LICENSE.txt), Apache-2.0 |
| Jellyfin Media3 FFmpeg decoder 1.5.0+1 | [Jellyfin AndroidX Media](https://github.com/jellyfin/jellyfin-androidx-media/blob/master/LICENSE), GPL-3.0; FFmpeg and codec notices also apply |
| Google Play Billing and Cast SDKs | [Google Play SDK terms](https://developer.android.com/studio/terms); these are not relicensed by this repository |
| Gradle wrapper | [Gradle](https://github.com/gradle/gradle/blob/master/LICENSE), Apache-2.0 |
| JUnit, MockK, MockWebServer | Test dependencies; retain their upstream licenses |

The bundled FFmpeg decoder is not covered solely by Media3's Apache license. Preserve the decoder's license and provide the exact corresponding decoder/FFmpeg source and build configuration with binary releases. APKs and their source/notice archives are distributed through the combined repository's [GitHub releases](https://github.com/opisaac9001/Enve-Video-Player/releases).

The Enve logo master is in `BuildSupport/Branding`. Plex, Jellyfin, Emby, Silo, and Premiumize logos identify services; their owners retain trademark and artwork rights. Confirm applicable brand permissions before redistributing changed assets.

This is a direct-dependency inventory, not a substitute for reviewing the notices and transitive native libraries in a final distribution package.
