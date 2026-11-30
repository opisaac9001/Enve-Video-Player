import SwiftUI

struct CollectionEntry: Identifiable {
    let collection: MediaCollection
    let provider: MediaProvider
    // collection.id is already connection-scoped by the provider adapter.
    var id: String { collection.id }
}

struct ScanAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct UnsupportedLibraryPrompt: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    init(library: PlexLibrary) {
        switch library.kind {
        case .music where library.looksLikeAudiobooks:
            self.title = "Audiobook Library"
            self.message = "Enve Video Player plays video content. For audiobooks, download Enve Book Player from the App Store."
        case .music:
            self.title = "Music Library"
            self.message = "Enve Video Player plays video content. For music, download Enve Music Player from the App Store."
        case .photo:
            self.title = "Photo Library"
            self.message = "Photo libraries aren't supported yet in Enve Video Player."
        case .movie, .show:
            self.title = library.title
            self.message = ""
        }
    }
}

extension PlexLibrary {
    var isVideo: Bool {
        kind == .movie || kind == .show
    }

    var looksLikeAudiobooks: Bool {
        let lower = title.lowercased()
        return lower.contains("audiobook") || lower.contains("book") || lower.contains("novel")
    }
}

enum LibraryScanError {
    static func message(_ error: Error) -> String {
        if case JellyfinError.unauthorized = error {
            return "This account can’t trigger a server scan. Use an admin account."
        }
        return "Couldn’t start the scan. Check your connection and account permissions."
    }
}
