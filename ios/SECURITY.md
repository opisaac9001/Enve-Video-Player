# Security

Report vulnerabilities privately through the repository's Security tab when private reporting is enabled. Otherwise contact the maintainer through the project website before sharing details. Do not put credentials, private server addresses, library exports, or signed media URLs in public issues.

## Credentials and transport

Account credentials are stored in Keychain. Background download resume records may contain request credentials; they use iOS file protection and are excluded from backups.

This app connects to user-selected media servers. HTTP and self-signed TLS are intentionally supported. Use servers and networks you trust. Some media and image URLs carry credentials because playback frameworks cannot reliably attach headers; never log or share those URLs.

Keep local signing configuration, environment files, private keys, certificates, downloaded media, and diagnostic exports out of Git. Revoke any credential that was committed, even if it has since been deleted. A clean scanner result does not replace a manual review.

Before preparing a source release, run `scripts/check-public-source` and review the exported files. Publish a new source snapshot without private Git history; do not change the development repository's visibility.
