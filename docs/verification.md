# Source verification — 2026-11-30

This is the initial combined source snapshot. Both platforms were built from their exported directories without private signing files or sibling app checkouts. The initial publication contains source only; signed store packages are not part of this release.

## Changes

- Removed obsolete migration notes and comments that narrated implementation while retaining protocol, security, and state-ownership constraints.
- Fixed iOS Plex audio/subtitle selection when choosing another media version.
- Fixed iOS Plex selection, decision, and stop requests after a server endpoint changes.
- Fixed Android cleanup of an old Plex transcode session when another session starts during delayed stop reporting.
- Added regression tests, portable development/architecture guides, shared community documents, issue templates, and pinned CI actions.

## Exported-source checks

| Check | Result |
| --- | --- |
| iOS `EnvePlex` on iPhone Air | Build passed; 53 tests passed. |
| iOS `SiloTests` on iPhone Air | 23 tests passed; one live-server test skipped without isolated credentials. |
| `EnvePlexTV` generic tvOS Simulator | Build passed. |
| Production-player UI fixture | 5 tests passed on the exported source. |
| Android debug and unsigned release | Both builds passed. |
| Android unit tests | 100 passed; no failures or skips. |
| Android lint | No errors; 93 existing warnings and 9 hints, matching the development checkout. |
| Pixel 7a | Exported debug APK installed and launched; Home rendered and no app crash entries were found. |

Apple builds used the pinned MobileVLCKit 3.3.17 and TVVLCKit 3.7.3 frameworks from the previously checksum-verified download cache. The bootstrap script accepted the local cache and created the unsigned local configuration. Framework binaries and local configuration are ignored and excluded from the committed source.

The exported source and development checkout each passed all five production-player UI tests with synthetic media, covering AVKit/VLC playback controls, seeking, and orientation preferences. Both runs produced the same five existing AVAudioSession main-thread diagnostics.

No compiler errors or new compiler warnings were observed. The installed Xcode emits simulator runtime-version diagnostics. A newly created iOS 27 simulator had a transient launch crash before screenshot setup; a relaunch and subsequent browsing succeeded. Existing player-fixture AVAudioSession main-thread diagnostics are recorded separately from compiler warnings.

## Source hygiene

Gitleaks 8.30.1 found no matches in either development repository's history or tracked working source, and no matches in the exported source. Scanner results do not prove that every possible credential has been identified. The combined repository starts with new history and excludes private history, signing keys, account configuration, downloaded frameworks, build output, and historical handoffs.

Platform files match their reviewed source exports except for public contributor instructions and two trailing-blank-line fixes. Root community files are specific to this combined repository. Remote GitHub Actions results are available from the repository Actions tab after publication; local results above are recorded independently.

## Remaining coverage

Live authentication and playback across every provider, physical Apple TV, AirPlay, Chromecast, Google Play purchases, and store-signed packages were not comprehensively verified in this pass. Plex lifecycle and endpoint changes use deterministic regression fixtures; these do not replace live-server compatibility testing.

Before distributing binaries, complete the corresponding-source, notice, artwork, and signing checks in the platform third-party notices. This is a source-readiness report, not certification of App Store or Play Store release readiness.
