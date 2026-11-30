import Foundation

// Language values are lowercase names, "off", or an empty string for the server default.
enum PlaybackPreferences {
    static let preferredAudioKey = "enveplex.preferredAudioLanguage"
    static let preferredSubtitleKey = "enveplex.preferredSubtitleLanguage"

    static var preferredAudioLanguage: String { UserDefaults.standard.string(forKey: preferredAudioKey) ?? "" }
    static var preferredSubtitleLanguage: String { UserDefaults.standard.string(forKey: preferredSubtitleKey) ?? "" }

    /// The audio track id to pre-select, honoring the language preference then the
    /// server's selected/default.
    static func audioSelection(from tracks: [PlexVideoTrack]) -> Int? {
        let pref = preferredAudioLanguage
        if !pref.isEmpty, let match = tracks.first(where: { matches($0, pref) }) { return match.id }
        return tracks.first(where: { $0.isSelected })?.id
            ?? tracks.first(where: { $0.isDefault })?.id
            ?? tracks.first?.id
    }

    /// The subtitle track id to pre-select. "off" forces subtitles off; a language
    /// preference picks the first matching track; otherwise the server's selection.
    static func subtitleSelection(from tracks: [PlexVideoTrack]) -> Int {
        let pref = preferredSubtitleLanguage
        if pref == "off" { return PlexVideoTrack.subtitlesOffID }
        if !pref.isEmpty, let match = tracks.first(where: { matches($0, pref) }) { return match.id }
        return tracks.first(where: { $0.isSelected })?.id ?? PlexVideoTrack.subtitlesOffID
    }

    private static func matches(_ track: PlexVideoTrack, _ pref: String) -> Bool {
        track.language?.lowercased() == pref || track.languageCode?.lowercased() == pref
    }

    // Curated language list for the Settings pickers (value, label).
    static let languageOptions: [(value: String, label: String)] = [
        ("", "Auto"),
        ("english", "English"),
        ("spanish", "Spanish"),
        ("french", "French"),
        ("german", "German"),
        ("italian", "Italian"),
        ("portuguese", "Portuguese"),
        ("japanese", "Japanese"),
        ("korean", "Korean"),
        ("chinese", "Chinese"),
    ]
}
