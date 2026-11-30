# Security policy

Report vulnerabilities through GitHub's private security reporting when enabled, or email `enve.audiobook@gmail.com`. Do not post unpatched vulnerabilities or real credentials in public issues. Include reproduction steps, affected versions, and impact using synthetic data.

Security fixes target the current `main` branch. Older releases are not guaranteed ongoing support.

## Credentials and transport

Credentials belong in Keychain on Apple platforms and CredentialVault on Android. Keep tokens, private addresses, signed media URLs, diagnostic exports, and signing files out of source and public reports.

The apps intentionally support user-supplied HTTP and self-signed media servers. Some playback and image URLs contain credentials because those framework paths cannot reliably carry custom headers. Preserve these behaviors when making unrelated changes; transport changes require provider-level verification.

Apple background-download resume records can contain request credentials; they use file protection and are excluded from backups. Android rebuilds download authentication from CredentialVault. See each platform's security guide for details.

Before publishing, scan the final tracked snapshot and history, review every transferred path, and verify that ignored local files remain excluded. Revoke any exposed credential; deleting it from source does not revoke it.
