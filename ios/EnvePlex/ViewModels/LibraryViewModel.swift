import SwiftUI

enum WatchedFilter: CaseIterable, Hashable {
    case all, unwatched, watched

    var label: String {
        switch self {
        case .all: return "All"
        case .unwatched: return "Unwatched"
        case .watched: return "Watched"
        }
    }
}

enum DecadeFilter: CaseIterable, Hashable {
    case all, the2020s, the2010s, the2000s, the1990s, older

    var label: String {
        switch self {
        case .all:      return "Any Year"
        case .the2020s: return "2020s"
        case .the2010s: return "2010s"
        case .the2000s: return "2000s"
        case .the1990s: return "1990s"
        case .older:    return "Older"
        }
    }

    func contains(year: Int?) -> Bool {
        guard self != .all else { return true }
        guard let year else { return false }
        switch self {
        case .all:      return true
        case .the2020s: return (2020...2029).contains(year)
        case .the2010s: return (2010...2019).contains(year)
        case .the2000s: return (2000...2009).contains(year)
        case .the1990s: return (1990...1999).contains(year)
        case .older:    return year < 1990
        }
    }
}

enum LibraryQuickFilter: CaseIterable, Hashable {
    case all, recentDownloads, recentlyAired

    var label: String {
        switch self {
        case .all: return "All Titles"
        case .recentDownloads: return "Recent Downloads"
        case .recentlyAired: return "Recently Aired"
        }
    }
}

@MainActor
@Observable
final class LibraryViewModel {
    var items: [PlexHubItem] = []
    var continueWatchingItems: [PlexHubItem] = []
    var genres: [PlexGenre] = []
    var selectedGenres: Set<String> = []  // genre keys
    var quickFilter: LibraryQuickFilter = .all
    var watchedFilter: WatchedFilter = .all
    var decadeFilter: DecadeFilter = .all
    var sort: PlexLibrarySort = .title
    var sortDirection: PlexSortDirection = .ascending
    var isLoading = false
    var errorText: String?
    var isListMode = false
    var catalogProgress: MediaCatalogProgress?
    var metadataMatchProgress: MediaMetadataBatchProgress?
    private var downloadRevision = 0
    private var catalogProgressTask: Task<Void, Never>?

    private var currentLibrary: PlexLibrary?
    private var provider: MediaProvider?
    private var sortBeforeRecentlyAired: (sort: PlexLibrarySort, direction: PlexSortDirection)?

    private var selectedGenreTitles: Set<String> {
        Set(genres.filter { selectedGenres.contains($0.key) }.map { $0.title })
    }

    var supportsRecentlyAired: Bool {
        currentLibrary?.kind.isVideo == true
    }

    var supportsAutomaticMetadataMatching: Bool {
        provider?.supportsAutomaticMetadataMatching == true
    }

    var filteredItems: [PlexHubItem] {
        let downloadDates = quickFilter == .recentDownloads ? recentDownloadDates() : [:]
        let filtered = items.filter { item in
            if quickFilter == .recentDownloads, downloadDates[item.ratingKey] == nil {
                return false
            }
            switch watchedFilter {
            case .all:       break
            case .watched:   if !item.isWatched { return false }
            case .unwatched: if item.isWatched { return false }
            }
            if !decadeFilter.contains(year: item.year) { return false }
            // Server narrows to the first selected genre; intersect the rest client-side.
            let titles = selectedGenreTitles
            if titles.count > 1 {
                let itemGenres = Set(item.genres)
                if !titles.isSubset(of: itemGenres) { return false }
            }
            return true
        }
        guard quickFilter == .recentDownloads else { return filtered }
        return filtered.sorted {
            downloadDates[$0.ratingKey, default: .distantPast]
                > downloadDates[$1.ratingKey, default: .distantPast]
        }
    }

    func imageURL(path: String?, width: Int = 200, height: Int = 300) -> URL? {
        guard let path, let provider else { return nil }
        return provider.imageURL(path: path, width: width, height: height)
    }

    func load(library: PlexLibrary, provider: MediaProvider) async {
        currentLibrary = library
        self.provider = provider
        catalogProgressTask?.cancel()
        catalogProgressTask = Task { [weak self, weak provider] in
            guard let provider else { return }
            for await progress in provider.catalogProgressUpdates() {
                guard !Task.isCancelled else { return }
                self?.catalogProgress = progress?.isScanning == true ? progress : nil
            }
        }
        sort = PlexLibrarySort.options(for: library.kind).first ?? .title
        sortDirection = sort.defaultDirection
        sortBeforeRecentlyAired = nil
        async let continueWatching: Void = fetchContinueWatching()
        await fetchItems()
        await continueWatching
        await fetchGenres(library: library)
    }

    func applyBestMetadataMatches() async -> MediaMetadataBatchProgress? {
        guard let provider, provider.supportsAutomaticMetadataMatching, metadataMatchProgress == nil else {
            return nil
        }
        let result = await provider.applyBestMetadataMatches { [weak self] progress in
            self?.metadataMatchProgress = progress
        }
        metadataMatchProgress = nil
        await refresh()
        return result
    }

    func applySort(_ newSort: PlexLibrarySort, direction: PlexSortDirection? = nil) async {
        quickFilter = .all
        sortBeforeRecentlyAired = nil
        sort = newSort
        sortDirection = direction ?? newSort.defaultDirection
        await fetchItems()
    }

    func applyQuickFilter(_ filter: LibraryQuickFilter) async {
        guard let library = currentLibrary else { return }
        quickFilter = filter
        switch filter {
        case .recentDownloads:
            await resolveMissingDownloadContexts()
            return
        case .all:
            guard let previousSort = sortBeforeRecentlyAired else { return }
            sort = previousSort.sort
            sortDirection = previousSort.direction
            sortBeforeRecentlyAired = nil
        case .recentlyAired:
            guard library.kind.isVideo else {
                quickFilter = .all
                return
            }
            if sortBeforeRecentlyAired == nil {
                sortBeforeRecentlyAired = (sort, sortDirection)
            }
            sort = library.kind == .show ? .lastEpisodeAired : .originallyAvailableAt
            sortDirection = sort.defaultDirection
        }
        await fetchItems()
    }

    /// Re-reads the current library with the in-session sort/filters — used to
    /// refresh watched/progress state after playback ends.
    func refresh() async {
        async let continueWatching: Void = fetchContinueWatching()
        await fetchItems()
        await continueWatching
    }

    func toggleGenre(_ genre: PlexGenre) async {
        if selectedGenres.contains(genre.key) {
            selectedGenres.remove(genre.key)
        } else {
            selectedGenres.insert(genre.key)
        }
        await fetchItems()
    }

    func clearGenres() async {
        guard !selectedGenres.isEmpty else { return }
        selectedGenres.removeAll()
        await fetchItems()
    }

    func downloadsDidChange() {
        downloadRevision += 1
    }

    // Bumped on every fetch so a sort/filter change abandons the previous
    // fetch's remaining pages instead of interleaving into the new list.
    private var fetchGeneration = 0

    private func fetchItems() async {
        guard let library = currentLibrary, let provider else { return }
        fetchGeneration += 1
        let generation = fetchGeneration
        isLoading = true
        errorText = nil
        items = []
        let pageSize = 200
        do {
            let first = try await provider.fetchItems(
                library: library,
                sort: sort,
                direction: sortDirection,
                genreKey: selectedGenres.first,
                offset: 0,
                limit: pageSize
            )
            guard generation == fetchGeneration else { return }
            items = first
            // The grid renders now; remaining pages stream in behind it.
            isLoading = false
            guard first.count == pageSize else { return }
            var offset = pageSize
            while true {
                let page = try await provider.fetchItems(
                    library: library,
                    sort: sort,
                    direction: sortDirection,
                    genreKey: selectedGenres.first,
                    offset: offset,
                    limit: pageSize
                )
                guard generation == fetchGeneration else { return }
                items.append(contentsOf: page)
                if page.count < pageSize { break }
                offset += pageSize
            }
        } catch {
            guard generation == fetchGeneration else { return }
            errorText = error.localizedDescription
            isLoading = false
        }
    }

    func toggleWatched(item: PlexHubItem) async {
        guard let provider else { return }
        let key = item.ratingKey
        if item.isWatched {
            await provider.setUnwatched(ratingKey: key)
        } else {
            await provider.setWatched(ratingKey: key)
        }
        // Refresh just the affected item so the UI reflects the new state immediately.
        if let fresh = try? await provider.fetchItem(ratingKey: key) {
            if let idx = items.firstIndex(where: { $0.ratingKey == key }) {
                items[idx] = fresh
            }
        }
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }

    private func fetchContinueWatching() async {
        guard let library = currentLibrary, let provider, library.kind.isVideo else {
            continueWatchingItems = []
            return
        }
        let sectionID = rawSectionID(library.id)
        let libraryItemKeys = Set(items.map(\.ratingKey))
        let onDeck = (try? await provider.fetchOnDeck(library: library, limit: 20)) ?? []
        continueWatchingItems = Array(
            onDeck
                .filter { item in
                    if let itemSectionID = item.librarySectionID {
                        return rawSectionID(itemSectionID) == sectionID
                    }
                    return libraryItemKeys.contains(item.libraryItemRatingKey)
                }
                .prefix(20)
        )
    }

    private func recentDownloadDates() -> [String: Date] {
        _ = downloadRevision
        guard let library = currentLibrary, let provider else { return [:] }
        let sectionID = rawSectionID(library.id)
        var dates: [String: Date] = [:]

        for download in PlexDownloadService.shared.downloads
            where download.status == .completed
                && belongsToCurrentProvider(download, provider: provider) {
            if let downloadSectionID = download.librarySectionID,
               rawSectionID(downloadSectionID) != sectionID {
                continue
            }

            if let libraryItemRatingKey = download.libraryItemRatingKey {
                dates[libraryItemRatingKey] = max(dates[libraryItemRatingKey] ?? .distantPast, download.addedAt)
                continue
            }

            if download.isMovie {
                dates[download.mediaRatingKey] = max(
                    dates[download.mediaRatingKey] ?? .distantPast,
                    download.addedAt
                )
            } else {
                for item in items where downloadTitle(download.displayTitle, belongsTo: item) {
                    dates[item.ratingKey] = max(dates[item.ratingKey] ?? .distantPast, download.addedAt)
                }
            }
        }
        return dates
    }

    private func resolveMissingDownloadContexts() async {
        guard let provider else { return }
        let unresolved = PlexDownloadService.shared.downloads.filter {
            $0.status == .completed
                && ($0.librarySectionID == nil || $0.libraryItemRatingKey == nil)
                && belongsToCurrentProvider($0, provider: provider)
        }
        guard !unresolved.isEmpty else { return }

        for download in unresolved {
            guard let item = try? await provider.fetchItem(ratingKey: download.mediaRatingKey) else { continue }
            PlexDownloadService.shared.updateLibraryContext(
                downloadID: download.id,
                librarySectionID: item.librarySectionID,
                libraryItemRatingKey: item.libraryItemRatingKey
            )
        }
        downloadsDidChange()
    }

    private func belongsToCurrentProvider(_ download: PlexDownload, provider: MediaProvider) -> Bool {
        download.sourceKey == provider.connectionId.uuidString
            || (download.sourceKey == "legacy" && provider.acceptsLegacyDownloads)
    }

    private func downloadTitle(_ displayTitle: String, belongsTo item: PlexHubItem) -> Bool {
        guard case .show = item else { return false }
        return displayTitle == item.title
            || displayTitle.hasPrefix("\(item.title) ·")
            || displayTitle.hasPrefix("\(item.title) —")
    }

    private func rawSectionID(_ value: String) -> String {
        value.split(separator: ":").last.map(String.init) ?? value
    }

    private func fetchGenres(library: PlexLibrary) async {
        guard let provider else { genres = []; return }
        genres = (try? await provider.fetchGenres(library: library)) ?? []
    }
}
