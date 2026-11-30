# Changelog

## Initial combined source snapshot — 2026-11-30

- Combined native Apple and Android source under `ios/` and `android/`.
- Added shared setup, architecture, contribution, support, security, and release documentation.
- Removed obsolete porting notes and generated walkthrough comments while preserving protocol and security constraints.
- Kept credentials and local signing configuration outside the source snapshot.
- Corrected Plex track selection for alternate Apple video versions and connection recovery during playback preparation.
- Prevented delayed Android playback cleanup from stopping a replacement session.

See [verification](docs/verification.md) for tested behavior and remaining coverage. This is a source snapshot, not a signed binary release.
