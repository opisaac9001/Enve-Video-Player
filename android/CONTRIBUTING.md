# Contributing

Read [README.md](README.md) for setup and [SECURITY.md](SECURITY.md) before reporting security issues.

Keep changes focused. Follow the existing provider boundaries and platform conventions. Comments should explain constraints and non-obvious decisions. Avoid placeholder behavior, speculative abstractions, and unrelated formatting.

Include the problem, the changed behavior, and the commands and device workflows you verified. Use synthetic media and accounts in tests. Never attach credentials or private library data. A successful build alone does not verify playback: exercise start, pause, seek, resume, tracks, downloads, and error recovery when affected.

Run `./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug`, then exercise changes on an Android device.
