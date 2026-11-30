import SwiftUI

@MainActor
@Observable
final class CollectionViewModel {
    var items: [PlexHubItem] = []
    var isLoading = false
    var errorText: String?

    private var provider: MediaProvider?
    private var collectionId: String?

    func imageURL(path: String?, width: Int = 200, height: Int = 300) -> URL? {
        guard let path, let provider else { return nil }
        return provider.imageURL(path: path, width: width, height: height)
    }

    func load(collectionId: String, provider: MediaProvider) async {
        self.collectionId = collectionId
        self.provider = provider
        await fetchItems()
    }

    private func fetchItems() async {
        guard let provider, let collectionId else { return }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        items = []
        let pageSize = 200
        var offset = 0
        do {
            while true {
                let page = try await provider.fetchCollectionItems(
                    collectionId: collectionId,
                    offset: offset,
                    limit: pageSize
                )
                items.append(contentsOf: page)
                if page.count < pageSize { break }
                offset += pageSize
            }
        } catch {
            errorText = error.localizedDescription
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
        if let fresh = try? await provider.fetchItem(ratingKey: key),
           let idx = items.firstIndex(where: { $0.ratingKey == key }) {
            items[idx] = fresh
        }
        NotificationCenter.default.post(name: .watchedStateChanged, object: nil)
    }
}
