# Source release verification — 2026-11-30

## Security and source checks

Gitleaks 8.30.1 found no matches in all local Git refs or the tracked working files in either platform repository. This is a scanner result, not proof that every possible credential has been identified. Local signing settings, keystores, framework binaries, build output, and environment files are excluded from source exports.

Fixed runtime credential duplication: unused Emby Connect access keys in both connection stores; iOS Plex tokens in cached server metadata; token-bearing Android widget artwork URLs. Legacy values are migrated/scrubbed. iOS source removal also deletes Silo refresh/profile keys. Plex authentication response logging was removed.

Developer team IDs were removed from tracked build settings. Xcode now reads an optional ignored local configuration through `Configs/Base.xcconfig`; Android release builds can be unsigned when local signing configuration is absent. Contributor setup, security guidance, third-party notices, source export scripts, and pinned secret-check CI were added. Historical handoffs and private Git history are not exported.

## Current verification

- iOS `EnvePlex` iPhone Air XCTest: 53 passed, no failures. Includes selected-version Plex track mapping and endpoint-recovery regressions.
- Production AVKit/VLC player-control fixture: 5 passed using synthetic media.
- `EnvePlexTV` generic tvOS Simulator build: passed.
- Android `:app:assembleDebug :app:testDebugUnitTest :app:lintDebug`: passed, 100 unit tests, no failures. New regressions cover delayed stop reporting, provider recreation, and transcode-session ownership.
- Android lint: 93 existing warnings and 9 hints; no errors or new warning categories from this change.
- No compiler errors or new compiler warnings. Xcode emits simulator runtime-version diagnostics; the player fixture retains existing AVAudioSession main-thread diagnostics.

The November 24 pass also verified Silo contract tests (23 passed, one live-server test skipped), authenticated self-signed WebDAV playback on a Pixel 7a, and builds from a sanitized export using the pinned frameworks, including an unsigned Android release. These are earlier results, not a claim that every live provider was retested on November 30. The combined repository records its own final exported-build results in `docs/verification.md`.

## Changes in this snapshot

Plex audio/subtitle choices now follow the selected media version on iOS; selection, decision, and stop requests recover when the active server endpoint changes. Android captures the owning transcode session before delayed stop reporting so cleanup cannot stop a newer session. Regression tests cover these cases.

Obsolete porting notes and comments that narrated implementation were removed. Portable development and architecture guides replace private workspace instructions in the export. Shared community files, issue templates, and CI belong at the combined repository root.

## Remaining release coverage

Publication and exported-source results are recorded in the [combined verification report](../../docs/verification.md). Live login/playback on every provider, physical Apple TV, AirPlay, Chromecast, Google Play purchases, and store-signed release packages were not comprehensively verified in this pass.

Premiumize now associates stable provider file IDs with the first observed legacy record key, preserving existing progress, metadata, and download associations across subsequent CDN link changes. Both platforms have persistence and connection-isolation regression tests. Records already orphaned by link changes before the association was created cannot be reliably reconstructed; live Premiumize service playback remains unverified.

Before shipping binaries, verify matching corresponding-source/notice packages for VLCKit and Jellyfin's GPL FFmpeg decoder and review provider artwork permissions. Source-release preparation does not certify binary-distribution compliance.
