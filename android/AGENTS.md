# Platform contributor guide

Read README.md, DEVELOPMENT.md, ARCHITECTURE.md, SECURITY.md, and THIRD_PARTY_NOTICES.md before editing. Preserve existing work and keep changes focused. Use idiomatic platform code; comments should explain constraints, not narrate implementation or past migrations.

Provider endpoints and authentication belong in the provider tree. Keep credentials in Keychain or CredentialVault. HTTP, self-signed media servers, and authentication on playback/image URLs are intentional compatibility requirements. Preserve stored identities and signing identifiers.

Run the owning platform's build and tests, then exercise affected behavior with synthetic media on a simulator or device. Review the full diff for private data, placeholders, and unrelated changes. Do not publish, push, change repository visibility, or alter signing identities without the user's request.
