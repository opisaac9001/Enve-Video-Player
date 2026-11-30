import Foundation

enum DedupKey {
    /// Normalised match key: fold case+diacritics, `&`→`and`, strip
    /// non-alphanumerics, drop a leading article, append year when known.
    static func make(title: String, year: Int?) -> String {
        let folded = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "&", with: "and")
            .lowercased()
        let stripped = String(folded.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == " "
        })
        var words = stripped.split(separator: " ").map(String.init)
        if let first = words.first, ["the", "a", "an"].contains(first) {
            words.removeFirst()
        }
        let core = words.joined(separator: " ")
        return year.map { "\(core)|\($0)" } ?? core
    }

    /// Dedup key for a hub item. Episodes key on show + SxxExx so the same
    /// episode title across different shows never merges; nil falls back to the
    /// item's own id (no merge).
    static func forItem(_ item: PlexHubItem) -> String {
        switch item {
        case .movie(let m):
            return "movie|" + make(title: m.title, year: m.year)
        case .show(let s):
            return "show|" + make(title: s.title, year: s.year)
        case .episode(let e):
            let show = make(title: e.grandparentTitle ?? e.title, year: nil)
            let s = e.parentIndex.map(String.init) ?? "?"
            let ep = e.index.map(String.init) ?? "?"
            return "ep|\(show)|s\(s)e\(ep)"
        case .album:
            return "album|" + item.id
        }
    }
}

struct DedupedHubItem: Identifiable {
    let id: String
    let primary: PlexHubItem
    let sources: [PlexHubItem]
}

@MainActor
func dedupeHubItems(_ items: [PlexHubItem]) -> [DedupedHubItem] {
    var buckets: [String: [PlexHubItem]] = [:]
    var order: [String] = []
    for item in items {
        let key = DedupKey.forItem(item)
        if buckets[key] == nil { order.append(key) }
        buckets[key, default: []].append(item)
    }
    return order.map { key in
        let group = buckets[key]!
        // Representative: prefer the copy with resume progress, then the richest.
        let primary = group.max { a, b in richness(a) < richness(b) } ?? group[0]
        return DedupedHubItem(id: key, primary: primary, sources: group)
    }
}

private func richness(_ item: PlexHubItem) -> Int {
    var score = 0
    if item.progressFraction != nil { score += 4 }
    if item.wideArtKey != nil { score += 2 }
    if item.thumbnailKey != nil { score += 1 }
    return score
}
