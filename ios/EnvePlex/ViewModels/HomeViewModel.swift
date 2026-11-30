import SwiftUI

@MainActor
@Observable
final class HomeViewModel {
    static let shared = HomeViewModel()

    var connection: PlexVideoService.ActiveConnection?
    var isLoading = false
    private(set) var hasLoaded = false
    var errorText: String?
    var selectedProviderID: UUID? = nil

    // Raw (unfiltered) data from load()
    private var allLibraries: [PlexLibrary] = []
    private var allOnDeck: [PlexHubItem] = []
    private var allRecentlyAdded: [PlexHubItem] = []
    private var allRecentlyWatched: [PlexHubItem] = []

    // Filtered views — what the UI binds to
    var libraries: [PlexLibrary] {
        guard let id = selectedProviderID else { return allLibraries }
        return allLibraries.filter { ownerByLibraryID[$0.id]?.connectionId == id }
    }
    var onDeck: [PlexHubItem] {
        dedupe(selectedProviderID.map { id in
            allOnDeck.filter { ownerByItemID[$0.id]?.connectionId == id }
        } ?? allOnDeck)
    }
    var recentlyAdded: [PlexHubItem] {
        dedupe(selectedProviderID.map { id in
            allRecentlyAdded.filter { ownerByItemID[$0.id]?.connectionId == id }
        } ?? allRecentlyAdded)
    }
    var recentlyWatched: [PlexHubItem] {
        dedupe(selectedProviderID.map { id in
            allRecentlyWatched.filter { ownerByItemID[$0.id]?.connectionId == id }
        } ?? allRecentlyWatched)
    }

    // Active providers with their display names for the filter chip row.
    // Only populated after the first load; empty = single provider (no chips shown).
    var filterProviders: [(id: UUID, name: String)] = []

    private var cachedResults: [UUID: ProviderLoadResult] = [:]
    private var loadGeneration = 0
    private var allProviders: [MediaProvider] {
        ConnectionStore.shared.mediaSourceConnections.compactMap {
            ProviderRegistry.shared.mediaProvider(for: $0)
        }
    }

    // Item id → owning provider, rebuilt on every load so image/playback calls
    // resolve against the source the item actually came from.
    private var ownerByItemID: [String: MediaProvider] = [:]
    private var ownerByLibraryID: [String: MediaProvider] = [:]

    func provider(forItemID id: String) -> MediaProvider? { ownerByItemID[id] }
    func provider(forLibrary lib: PlexLibrary) -> MediaProvider? { ownerByLibraryID[lib.id] }

    func imageURL(forItemID id: String, path: String?, width: Int = 300, height: Int = 450) -> URL? {
        guard let path, let p = ownerByItemID[id] else { return nil }
        return p.imageURL(path: path, width: width, height: height)
    }

    func load(clearExisting: Bool = false) async {
        loadGeneration &+= 1
        let generation = loadGeneration
        if clearExisting {
            allLibraries = []
            allOnDeck = []
            allRecentlyAdded = []
            allRecentlyWatched = []
            ownerByItemID = [:]
            ownerByLibraryID = [:]
            sourcesByItemID = [:]
            cachedResults = [:]
            hasLoaded = false
            errorText = nil
        }

        let provs = allProviders
        guard !provs.isEmpty else {
            connection = nil
            errorText = "No source connected. Add one in Settings."
            allLibraries = []; allOnDeck = []; allRecentlyAdded = []; allRecentlyWatched = []
            filterProviders = []
            cachedResults = [:]
            isLoading = false
            hasLoaded = true
            return
        }
        if let selectedProviderID,
           !provs.contains(where: { $0.connectionId == selectedProviderID }) {
            self.selectedProviderID = nil
        }
        connection = provs.compactMap { ($0 as? PlexMediaProvider)?.activeConnection() }.first
        isLoading = true
        errorText = nil
        defer {
            if generation == loadGeneration {
                isLoading = false
                hasLoaded = true
            }
        }

        // Show each source as it responds so an unreachable server cannot delay the others.
        let connections = ConnectionStore.shared.mediaSourceConnections
        filterProviders = provs.count > 1 ? provs.compactMap { p in
            connections.first { $0.id == p.connectionId }.map { (id: p.connectionId, name: $0.name) }
        } : []

        let activeProviderIDs = Set(provs.map(\.connectionId))
        cachedResults = cachedResults.filter { activeProviderIDs.contains($0.key) }

        // Keep provider ordering stable as results arrive independently.
        var results = Dictionary(uniqueKeysWithValues: provs.enumerated().compactMap { index, provider in
            cachedResults[provider.connectionId].map { (index, $0) }
        })
        await withTaskGroup(of: (Int, ProviderLoadResult).self) { group in
            for (idx, p) in provs.enumerated() {
                group.addTask { (idx, await self.loadOneProvider(p)) }
            }
            for await (idx, entry) in group {
                guard generation == loadGeneration else {
                    group.cancelAll()
                    return
                }
                if entry.libsError == nil || cachedResults[entry.provider.connectionId] == nil {
                    cachedResults[entry.provider.connectionId] = entry
                }
                results[idx] = cachedResults[entry.provider.connectionId]
                applyState(provs: provs, results: results)
            }
        }
    }

    private func applyState(provs: [MediaProvider], results: [Int: ProviderLoadResult]) {
        var libs: [PlexLibrary] = []
        var deck: [PlexHubItem] = []
        var recent: [PlexHubItem] = []
        var watched: [PlexHubItem] = []
        var libOwner: [String: MediaProvider] = [:]
        var itemOwner: [String: MediaProvider] = [:]
        var anySucceeded = false
        var firstError: String?

        let visibility = LibraryVisibilityStore.shared
        for idx in provs.indices {
            guard let entry = results[idx] else { continue }
            let p = entry.provider
            func isVisible(_ item: PlexHubItem) -> Bool {
                guard let section = item.librarySectionID else { return true }
                return !visibility.isHidden(connectionID: p.connectionId, libraryID: section)
            }
            if let err = entry.libsError {
                if firstError == nil { firstError = err }
            } else {
                let visibleLibs = entry.libs.filter {
                    !visibility.isHidden(connectionID: p.connectionId, libraryID: $0.id)
                }
                for l in visibleLibs { libOwner[l.id] = p }
                libs.append(contentsOf: visibleLibs)
                anySucceeded = true
            }
            for i in entry.deck where isVisible(i) { itemOwner[i.id] = p; deck.append(i) }
            for i in entry.recent where isVisible(i) { itemOwner[i.id] = p; recent.append(i) }
            for i in entry.watched where isVisible(i) { itemOwner[i.id] = p; watched.append(i) }
        }

        // Collapse the same title across sources into one card; remember the
        // alternates so the user can pick a source at play time.
        var altSources: [String: [PlexHubItem]] = [:]
        func collapse(_ items: [PlexHubItem]) -> [PlexHubItem] {
            dedupeHubItems(items).map { group in
                if group.sources.count > 1 {
                    altSources[group.primary.id] = group.sources
                }
                return group.primary
            }
        }

        ownerByLibraryID = libOwner
        ownerByItemID = itemOwner
        _ = collapse(deck + recent + watched)
        sourcesByItemID = altSources
        allLibraries = libs
        // Continue Watching is chronological across all sources (most recently
        // played first), not grouped by whichever server loaded first.
        allOnDeck = deck.sorted { ($0.lastViewedAt ?? .distantPast) > ($1.lastViewedAt ?? .distantPast) }
        allRecentlyAdded = recent
        allRecentlyWatched = watched
        // Only surface an error once every provider has answered and all failed —
        // a single early failure shouldn't flash an error while others load.
        errorText = anySucceeded ? nil : (results.count == provs.count ? firstError : nil)
    }

    private func dedupe(_ items: [PlexHubItem]) -> [PlexHubItem] {
        dedupeHubItems(items).map(\.primary)
    }

    struct ProviderLoadResult: Sendable {
        let provider: MediaProvider
        let libs: [PlexLibrary]
        let libsError: String?      // non-nil → fetchLibraries() threw
        let deck: [PlexHubItem]
        let recent: [PlexHubItem]
        let watched: [PlexHubItem]
    }

    private func loadOneProvider(_ p: MediaProvider) async -> ProviderLoadResult {
        async let libsTask = p.fetchLibraries()
        async let deckTask = try? p.fetchOnDeck(limit: 20)
        async let recentTask = try? p.fetchRecentlyAdded(limit: 30)
        async let watchedTask = try? p.fetchRecentlyWatched(limit: 20)
        let libs: [PlexLibrary]
        let libsError: String?
        do {
            libs = try await libsTask
            libsError = nil
        } catch {
            libs = []
            libsError = error.localizedDescription
        }
        return ProviderLoadResult(
            provider: p,
            libs: libs,
            libsError: libsError,
            deck: (await deckTask) ?? [],
            recent: (await recentTask) ?? [],
            watched: (await watchedTask) ?? []
        )
    }

    // Item id → every source copy (only set when there's more than one).
    private var sourcesByItemID: [String: [PlexHubItem]] = [:]

    /// Sources for an item, each paired with its owning provider, for the
    /// play-time "Play from…" picker. Empty when the item is single-source.
    func sources(forItemID id: String) -> [(item: PlexHubItem, provider: MediaProvider)] {
        (sourcesByItemID[id] ?? []).compactMap { item in
            ownerByItemID[item.id].map { (item, $0) }
        }
    }

    func markWatched(_ ratingKey: String, itemID: String) {
        guard let p = ownerByItemID[itemID] else { return }
        Task {
            await p.setWatched(ratingKey: ratingKey)
            await load()
            NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
        }
    }

    func markUnwatched(_ ratingKey: String, itemID: String) {
        guard let p = ownerByItemID[itemID] else { return }
        Task {
            await p.setUnwatched(ratingKey: ratingKey)
            await load()
            NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
        }
    }

    func toggleWatched(item: PlexHubItem) {
        if item.isWatched {
            markUnwatched(item.ratingKey, itemID: item.id)
        } else {
            markWatched(item.ratingKey, itemID: item.id)
        }
    }
}
