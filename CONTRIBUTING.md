# Contributing

Focused bug fixes, accessibility improvements, provider work, tests, and documentation are welcome. Search existing issues before starting; discuss large features, dependencies, or architecture changes with the maintainer first.

Read the owning platform's `DEVELOPMENT.md`, `ARCHITECTURE.md`, and contributor instructions. Keep each change about one problem. Use idiomatic Swift or Kotlin, existing provider boundaries, and comments that explain constraints rather than narrate code.

Before submitting:

1. Review the full diff for unrelated changes, generated commentary, private data, and debug output.
2. Build the affected targets and run their tests with no new errors or warnings.
3. Exercise changed behavior on a simulator or device, including playback and failure recovery when affected.
4. Run the platform's `scripts/check-public-source` and update relevant documentation.
5. Describe the user-visible result and exact verification in the pull request; include screenshots for UI changes.

Use synthetic accounts and media in fixtures. Never share credentials, signed media URLs, private server addresses, or personal library details. Report vulnerabilities using [SECURITY.md](SECURITY.md).

By intentionally submitting a contribution, you license it under the repository's AGPL-3.0-only license. You retain ownership of your contribution; third-party code must retain its required notices.
