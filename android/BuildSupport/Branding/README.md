# Enve Video Player branding

`enve-video-player.svg` is the selected Video Collection logo: five DVD cases behind a video playback card, on a wooden shelf. It is copied unchanged from the iOS app's production master (`Enve Video Player iOS/BuildSupport/Branding/enve-video-player.svg`, selected as option C in that repo's `docs/branding/video-library/`). The SVG is the editable master; edit it on iOS first and copy it here.

## Derived Android assets

| Asset | How it is produced |
| --- | --- |
| `app/src/main/res/drawable/enve_video_logo.xml` | VectorDrawable of the master without its background rect (welcome, Home header, About). |
| `app/src/main/res/drawable/ic_launcher_foreground.xml` | Same artwork scaled to 0.7 about its visual centre so it sits inside the adaptive-icon safe zone. Also the splash icon. |
| `app/src/main/res/drawable/ic_launcher_monochrome.xml` | Themed-icon layer: card with the play symbol and progress track cut out, cases at 55% alpha, shelf solid. |
| `app/src/main/res/values/colors.xml` `ic_launcher_background` | The master's `#2D2322` background. |
| `app/src/main/res/mipmap-*/ic_launcher.png`, `ic_launcher_round.png` | Legacy rasters, rendered from the master with `rsvg-convert` (round = circular mask via ImageMagick). |

`generate_drawables.py` writes the three VectorDrawables. Its shape table mirrors the master's geometry, so update both together:

```bash
python3 -I BuildSupport/Branding/generate_drawables.py app/src/main/res/drawable
for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  d=${pair%%:*}; s=${pair##*:}; out=app/src/main/res/mipmap-$d
  rsvg-convert -w $s -h $s BuildSupport/Branding/enve-video-player.svg -o $out/ic_launcher.png
  magick $out/ic_launcher.png \( -size ${s}x${s} xc:none -fill white -draw "circle $((s/2)),$((s/2)) $((s/2)),0" \) \
    -compose DstIn -composite $out/ic_launcher_round.png
done
```
