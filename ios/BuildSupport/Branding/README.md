# Enve Video Player branding

`enve-video-player.svg` is the selected Video Collection logo: five DVD cases behind a video playback card, on a wooden shelf. It represents movies and TV shows and uses the Book Player's warm illustrated palette.

The SVG is the editable master. Its `background`, `cases`, and `foreground` groups also define the Apple TV icon layers. Preserve their ordering and shared coordinates when editing.

From the repository root, regenerate all assets with:

```sh
scripts/generate-branding
```

Requires Python 3 and `rsvg-convert` from librsvg (`brew install librsvg`). Top Shelf typography uses Georgia and Helvetica on macOS.

The generator writes the opaque iOS app icon, transparent vector logo assets for iOS and tvOS, three Apple TV icon layers at every existing catalog size, and standard/wide Top Shelf artwork at 1× and 2×. Edit the master and generator rather than individual generated images.

## Interface

The app carries the same palette into its shared SwiftUI design systems: `MarqueePalette` on iPhone/iPad and `HearthTokens` on Apple TV. Brown and chocolate surfaces, cream text, amber accents, dark outlines, case-style artwork frames, and wood shelf edges connect the interface to the logo. Poster artwork retains its original colors.

Light mode uses paper and dark ink; OLED mode retains a black canvas. Custom accents and the iOS Liquid Glass option remain available. Remote focus, navigation geometry, and connection behavior are independent of these visual treatments.
