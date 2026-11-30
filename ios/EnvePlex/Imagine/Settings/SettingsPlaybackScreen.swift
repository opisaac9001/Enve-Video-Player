import SwiftUI

struct SettingsPlaybackScreen: View {
    @ObservedObject var vm: SettingsViewModel
    @AppStorage("enveplex.allowPortraitInPlayer") private var allowPortraitInPlayer = false
    @AppStorage("enveplex.downloadQuality") private var downloadQualityRaw = PlexVideoQuality.high.rawValue
    @AppStorage("enveplex.playerSwipeGesturesEnabled") private var swipeGesturesEnabled = true
    @AppStorage(PlaybackPreferences.preferredAudioKey) private var preferredAudio = ""
    @AppStorage(PlaybackPreferences.preferredSubtitleKey) private var preferredSubtitle = ""

    @Environment(\.marquee) private var marquee

    private var subtitleLanguageOptions: [(value: String, label: String)] {
        PlaybackPreferences.languageOptions + [("off", "Off")]
    }

    var body: some View {
        MarqueeSettingsLayout(title: "Playback") {
            MarqueeSettingsHero(
                title: "Playback",
                subtitle: "Control streaming quality and which player engine is used."
            )

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Quality",
                    subtitle: "Default streaming and download quality"
                )
                MarqueePickerRow(title: "Streaming Quality", icon: "film.stack") {
                    Picker("", selection: $vm.defaultVideoQuality) {
                        ForEach(PlexVideoQuality.allCases) { q in Text(q.shortLabel).tag(q) }
                    }
                    .pickerStyle(.menu)
                    .tint(marquee.ember)
                }
                MarqueeDivider()
                MarqueePickerRow(title: "Download Quality", icon: "arrow.down.circle") {
                    Picker("", selection: $downloadQualityRaw) {
                        ForEach(PlexVideoQuality.allCases) { q in Text(q.shortLabel).tag(q.rawValue) }
                    }
                    .pickerStyle(.menu)
                    .tint(marquee.ember)
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Languages",
                    subtitle: "Preferred audio and subtitle tracks for new playback"
                )
                MarqueePickerRow(title: "Audio Language", icon: "waveform") {
                    Picker("", selection: $preferredAudio) {
                        ForEach(PlaybackPreferences.languageOptions, id: \.value) { Text($0.label).tag($0.value) }
                    }
                    .pickerStyle(.menu)
                    .tint(marquee.ember)
                }
                MarqueeDivider()
                MarqueePickerRow(title: "Subtitle Language", icon: "captions.bubble") {
                    Picker("", selection: $preferredSubtitle) {
                        ForEach(subtitleLanguageOptions, id: \.value) { Text($0.label).tag($0.value) }
                    }
                    .pickerStyle(.menu)
                    .tint(marquee.ember)
                }
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Player",
                    subtitle: "Engine used for unsupported containers"
                )
                MarqueeSettingsToggleRow(
                    title: "Use VLC for unsupported video",
                    subtitle: "MKV/AVI and other containers AVPlayer can't decode. Streaming from Plex still uses the native player.",
                    icon: "play.rectangle",
                    isOn: $vm.vlcEnabled
                )
                MarqueeDivider()
                MarqueeSettingsToggleRow(
                    title: "Allow Portrait During Playback",
                    subtitle: "By default the player locks to landscape on iPhone. Turn this on to allow portrait when the device is rotated.",
                    icon: "iphone.gen3",
                    isOn: $allowPortraitInPlayer
                )
                MarqueeDivider()
                MarqueeSettingsToggleRow(
                    title: "Player Swipe Gestures",
                    subtitle: "Swipe vertically on the right to change volume or horizontally to seek. Turn this off to avoid accidental changes.",
                    icon: "hand.draw",
                    isOn: $swipeGesturesEnabled
                )
            }

            MarqueeSettingsCard {
                MarqueeSettingsSection(
                    title: "Subtitles",
                    subtitle: "Size, color, and background for the native player"
                )
                MarqueeSubtitleStylePickers()
            }
        }
    }
}

/// Shared picker row: icon circle + title + trailing menu picker.
struct MarqueePickerRow<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    @Environment(\.marquee) private var marquee

    var body: some View {
        HStack(spacing: 12) {
            MarqueeIconCircle(systemName: icon)
            Text(title)
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.text)
            Spacer()
            content()
        }
        .padding(.vertical, 4)
    }
}

// Three pickers that drive `SubtitleStyle.apply(to:)` at playback start.
// "System" entries defer to the iOS Accessibility caption settings.
private struct MarqueeSubtitleStylePickers: View {
    @AppStorage(SubtitleStyle.scaleKey) private var scale: Double = 1.0
    @AppStorage(SubtitleStyle.colorKey) private var colorRaw: String = SubtitleStyle.ColorChoice.system.rawValue
    @AppStorage(SubtitleStyle.backgroundKey) private var backgroundRaw: String = SubtitleStyle.BackgroundChoice.system.rawValue

    @Environment(\.marquee) private var marquee

    // No "Medium" entry: scale 1.0 applies no override, which is exactly "System".
    private let scaleOptions: [(label: String, value: Double)] = [
        ("System", 1.0), ("Small", 0.75),
        ("Large", 1.25), ("Extra Large", 1.5), ("Huge", 2.0)
    ]

    var body: some View {
        VStack(spacing: 0) {
            MarqueePickerRow(title: "Size", icon: "textformat.size") {
                Picker("", selection: $scale) {
                    ForEach(scaleOptions, id: \.value) { opt in
                        Text(opt.label).tag(opt.value)
                    }
                }
                .pickerStyle(.menu)
                .tint(marquee.ember)
            }
            MarqueeDivider()
            MarqueePickerRow(title: "Text Color", icon: "paintbrush") {
                Picker("", selection: $colorRaw) {
                    ForEach(SubtitleStyle.ColorChoice.allCases) { c in
                        Text(c.label).tag(c.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(marquee.ember)
            }
            MarqueeDivider()
            MarqueePickerRow(title: "Background", icon: "square.fill") {
                Picker("", selection: $backgroundRaw) {
                    ForEach(SubtitleStyle.BackgroundChoice.allCases) { b in
                        Text(b.label).tag(b.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(marquee.ember)
            }
        }
    }
}
