# Source releases

The combined repository receives reviewed source snapshots on `main`. Transfer files from the platform development repositories without copying their `.git` directories or merging private history.

1. Verify the source and destination identities, branch, and working-tree state. Preserve unrelated work.
2. Review the intended changes, run each platform's build and tests, and exercise affected workflows.
3. Export committed tracked files. Exclude local signing files, credentials, framework downloads, build output, private reports, and historical handoffs.
4. Compare the platform exports with the destination. Preserve root community files and merge platform documentation deliberately; never run an unreviewed root-level delete sync.
5. Review the complete destination diff, run both `scripts/check-public-source` checks, and inspect all exported paths for private data and machine-specific configuration.
6. Build and test from the destination directories. Record exact results and remaining provider/device coverage in `docs/verification.md`.
7. Commit reviewed files. Push only to the agreed destination when requested. Record the resulting commit and CI results after publication.

Creating or preparing a snapshot does not change visibility. For a new GitHub destination, select its owner/name and visibility explicitly before publication. Keep signed releases separate from source preparation; dependency notices, corresponding source, signing, purchases, and distribution checks still apply.
