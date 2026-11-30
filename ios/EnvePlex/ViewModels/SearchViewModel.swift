import SwiftUI
import Combine

@MainActor
@Observable
final class SearchViewModel {
    var query: String = ""
    var results: [PlexHubItem] = []
    var isLoading = false
    var errorText: String?

    private var searchTask: Task<Void, Never>?
    private var ownerByItemID: [String: MediaProvider] = [:]
    private var sourcesByItemID: [String: [PlexHubItem]] = [:]

    private var providers: [MediaProvider] {
        ConnectionStore.shared.mediaSourceConnections.compactMap {
            ProviderRegistry.shared.mediaProvider(for: $0)
        }
    }

    func provider(forItemID id: String) -> MediaProvider? { ownerByItemID[id] }

    func sources(forItemID id: String) -> [(item: PlexHubItem, provider: MediaProvider)] {
        (sourcesByItemID[id] ?? []).compactMap { item in
            ownerByItemID[item.id].map { (item, $0) }
        }
    }

    func onQueryChange() {
        searchTask?.cancel()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            results = []
            errorText = nil
            isLoading = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await performSearch()
        }
    }

    func reloadAfterConnectionChange() {
        searchTask?.cancel()
        results = []
        ownerByItemID = [:]
        sourcesByItemID = [:]
        errorText = nil
        isLoading = false
        onQueryChange()
    }

    func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let provs = providers
        guard !trimmed.isEmpty, !provs.isEmpty else {
            results = []
            return
        }
        isLoading = true
        errorText = nil
        defer { isLoading = false }

        var merged: [PlexHubItem] = []
        var owner: [String: MediaProvider] = [:]
        var anySucceeded = false
        var firstError: String?
        for p in provs {
            do {
                let hits = try await p.search(query: trimmed, limit: 30)
                anySucceeded = true
                let visible = hits.filter { hit in
                    guard let section = hit.librarySectionID else { return true }
                    return !LibraryVisibilityStore.shared.isHidden(connectionID: p.connectionId, libraryID: section)
                }
                for h in visible { owner[h.id] = p }
                merged.append(contentsOf: visible)
            } catch {
                if firstError == nil {
                    firstError = error.localizedDescription
                }
            }
        }
        guard !Task.isCancelled,
              query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
        else { return }
        errorText = anySucceeded ? nil : firstError
        ownerByItemID = owner
        var altSources: [String: [PlexHubItem]] = [:]
        results = dedupeHubItems(merged).map { group in
            if group.sources.count > 1 {
                altSources[group.primary.id] = group.sources
            }
            return group.primary
        }
        sourcesByItemID = altSources
    }

    func imageURL(forItemID id: String, path: String?, width: Int = 200, height: Int = 300) -> URL? {
        guard let path, let p = ownerByItemID[id] else { return nil }
        return p.imageURL(path: path, width: width, height: height)
    }

    func toggleWatched(item: PlexHubItem) async {
        guard let provider = ownerByItemID[item.id] else { return }
        let key = item.ratingKey
        if item.isWatched {
            await provider.setUnwatched(ratingKey: key)
        } else {
            await provider.setWatched(ratingKey: key)
        }
        if let fresh = try? await provider.fetchItem(ratingKey: key),
           let idx = results.firstIndex(where: { $0.id == item.id }) {
            results[idx] = fresh
            ownerByItemID[fresh.id] = provider
        }
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }
}
