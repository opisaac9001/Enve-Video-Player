# Third-party notices

## Playback libraries

The build downloads MobileVLCKit 3.3.17 and TVVLCKit 3.7.3 from VideoLAN using the exact archive names and SHA-256 checksums in `ci_scripts/ci_post_clone.sh`. Framework binaries are not included in the source snapshot.

VLCKit is distributed under [GNU LGPL 2.1](https://github.com/videolan/vlckit/blob/master/COPYING). Its libVLC and codec dependencies carry additional upstream notices. Keep the notices shipped with the exact framework distribution and obtain the matching corresponding source when distributing a binary. The source release license does not relicense these libraries.

- [VLCKit source](https://code.videolan.org/videolan/VLCKit)
- [VideoLAN binary archives](https://download.videolan.org/cocoapods/prod/)

## Artwork and system components

The Enve logo master is `BuildSupport/Branding/enve-video-player.svg`. Plex, Jellyfin, Emby, Silo, and Premiumize logos are third-party service identifiers; their owners retain trademark and artwork rights. Confirm the applicable brand permissions before redistributing changed assets. Apple frameworks, SF Symbols, and system fonts are supplied by the Apple SDK and operating system, not relicensed by this repository.

This inventory covers direct dependencies. A binary release requires the notices and corresponding source for its actual linked framework build and transitive codecs; a source scan alone does not verify that distribution package.
