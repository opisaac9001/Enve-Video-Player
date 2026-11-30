import SwiftUI

struct CollectionRoute_tvOS: Identifiable, Hashable {
    let collection: MediaCollection
    let provider: MediaProvider
    var id: String { "\(provider.connectionId)#\(collection.id)" }

    static func == (lhs: CollectionRoute_tvOS, rhs: CollectionRoute_tvOS) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// Poster grid for one collection — same engine as the iPhone collection grid.
struct CollectionGridView_tvOS: View {
    let route: CollectionRoute_tvOS
    let onOpenDetail: (DetailRoute_tvOS) -> Void

    @State private var vm = CollectionViewModel()
    @Environment(\.hearth) private var hearth

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 28)]

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header
                    content
                }
                .padding(.horizontal, 72)
                .padding(.top, 118)
                .padding(.bottom, 90)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await vm.load(collectionId: route.collection.id, provider: route.provider) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Overline_tvOS("Collection", color: hearth.ember)
            Text(route.collection.title)
                .font(.hearthDisplay(62))
                .lineLimit(1)
            if let summary = route.collection.summary, !summary.isEmpty {
                Text(summary)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: 1100, alignment: .leading)
            } else {
                Text("\(vm.items.count) title\(vm.items.count == 1 ? "" : "s")")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.items.isEmpty {
            ProgressView()
                .scaleEffect(1.6)
                .frame(maxWidth: .infinity, minHeight: 420)
        } else if let error = vm.errorText {
            Text(error)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 420)
        } else if vm.items.isEmpty {
            Text("This collection is empty.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 420)
        } else {
            LazyVGrid(columns: columns, spacing: 46) {
                ForEach(vm.items) { item in
                    PosterCard_tvOS(
                        title: item.title,
                        subtitle: item.subtitle,
                        imageURL: vm.imageURL(path: item.thumbnailKey, width: 480, height: 720),
                        progress: item.progressFraction,
                        watched: item.isWatched,
                        onToggleWatched: { Task { await vm.toggleWatched(item: item) } }
                    ) {
                        onOpenDetail(DetailRoute_tvOS(item: item, provider: route.provider))
                    }
                }
            }
            .padding(.top, 8)
        }
    }
}
