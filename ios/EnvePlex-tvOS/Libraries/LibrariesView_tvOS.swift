import SwiftUI

struct LibraryRoute_tvOS: Identifiable, Hashable {
    let library: PlexLibrary
    let provider: MediaProvider
    var id: String { "\(library.id)#\(provider.connectionId)" }

    static func == (lhs: LibraryRoute_tvOS, rhs: LibraryRoute_tvOS) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct LibrariesView_tvOS: View {
    let onOpenLibrary: (LibraryRoute_tvOS) -> Void
    let onOpenCollection: (CollectionRoute_tvOS) -> Void
    @Environment(\.hearth) private var hearth

    @State private var entries: [LibraryRoute_tvOS] = []
    @State private var collections: [CollectionRoute_tvOS] = []
    @State private var isLoading = true
    @State private var sourceFilter: UUID?
    @State private var loadErrors: [String] = []
    @State private var loadGeneration = 0

    init(
        onOpenLibrary: @escaping (LibraryRoute_tvOS) -> Void = { _ in },
        onOpenCollection: @escaping (CollectionRoute_tvOS) -> Void = { _ in }
    ) {
        self.onOpenLibrary = onOpenLibrary
        self.onOpenCollection = onOpenCollection
    }

    private let columns = [GridItem(.adaptive(minimum: 360), spacing: 40)]

    private var sources: [(id: UUID, name: String)] {
        var seen = Set<UUID>()
        var out: [(UUID, String)] = []
        for connection in ConnectionStore.shared.libraryStyleConnections {
            if entries.contains(where: { $0.provider.connectionId == connection.id && $0.library.kind.isVideo }), seen.insert(connection.id).inserted {
                out.append((connection.id, connection.name))
            }
        }
        return out
    }

    private var visibleEntries: [LibraryRoute_tvOS] {
        let videoEntries = entries.filter { $0.library.kind.isVideo }
        guard let sourceFilter else { return videoEntries }
        return videoEntries.filter { $0.provider.connectionId == sourceFilter }
    }

    var body: some View {
        TVScreen(title: "Libraries") {
            if isLoading {
                ProgressView()
                    .scaleEffect(1.6)
                    .frame(maxWidth: .infinity, minHeight: 420)
            } else {
                if !loadErrors.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        Label(entries.isEmpty ? "Libraries unavailable" : "Some sources are unavailable", systemImage: "exclamationmark.triangle")
                            .font(.title2.weight(.semibold))
                        Text(loadErrors.joined(separator: "\n"))
                            .font(.tvBody)
                            .foregroundStyle(.secondary)
                        Button("Retry") { Task { await load() } }
                            .buttonStyle(.envePrimary)
                            .accessibilityIdentifier("libraries.retry")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                } else if visibleEntries.isEmpty && visibleCollections.isEmpty {
                    Text("No movie or TV libraries found. Add a video source in Settings.")
                        .font(.tvBody)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 420)
                }
                if sources.count > 1 {
                    SourceFilterRow_tvOS(sources: sources, selection: $sourceFilter)
                }
                LazyVGrid(columns: columns, spacing: 40) {
                    ForEach(visibleEntries) { entry in
                        Button {
                            onOpenLibrary(entry)
                        } label: {
                            libraryCard(entry)
                        }
                        .buttonStyle(.posterFocus)
                    }
                }

                if !visibleCollections.isEmpty {
                    collectionsSection
                }
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .connectionsChanged)) { _ in
            Task { await load() }
        }
    }

    private struct LibraryLoadResult: Sendable {
        let index: Int
        let libraries: [PlexLibrary]
        let collections: [MediaCollection]
        let error: String?
    }

    private func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = entries.isEmpty && collections.isEmpty
        defer { if generation == loadGeneration { isLoading = false } }
        let connections = ConnectionStore.shared.libraryStyleConnections
        let providers = connections.compactMap { connection in
            ProviderRegistry.shared.mediaProvider(for: connection)
        }
        var results: [Int: LibraryLoadResult] = [:]
        await withTaskGroup(of: LibraryLoadResult.self) { group in
            for (index, provider) in providers.enumerated() {
                let sourceName = connections.first { $0.id == provider.connectionId }?.name ?? "Source"
                group.addTask {
                    async let collections = try? provider.fetchCollections(limit: 60)
                    do {
                        let libraries = try await provider.fetchLibraries()
                        return LibraryLoadResult(index: index, libraries: libraries, collections: await collections ?? [], error: nil)
                    } catch {
                        return LibraryLoadResult(index: index, libraries: [], collections: [], error: "\(sourceName): \(error.localizedDescription)")
                    }
                }
            }
            for await result in group {
                guard !Task.isCancelled, generation == loadGeneration else {
                    group.cancelAll()
                    return
                }
                results[result.index] = result
                entries = providers.indices.flatMap { index in
                    (results[index]?.libraries ?? []).map { LibraryRoute_tvOS(library: $0, provider: providers[index]) }
                }
                collections = providers.indices.flatMap { index in
                    (results[index]?.collections ?? []).map { CollectionRoute_tvOS(collection: $0, provider: providers[index]) }
                }
                loadErrors = providers.indices.compactMap { results[$0]?.error }
                if !entries.isEmpty || !collections.isEmpty { isLoading = false }
            }
        }
        guard !Task.isCancelled, generation == loadGeneration else { return }
        if providers.isEmpty {
            entries = []
            collections = []
            loadErrors = []
        }
        if let sourceFilter, !sources.contains(where: { $0.id == sourceFilter }) {
            self.sourceFilter = nil
        }
    }

    private var visibleCollections: [CollectionRoute_tvOS] {
        guard let sourceFilter else { return collections }
        return collections.filter { $0.provider.connectionId == sourceFilter }
    }

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ShelfHeader_tvOS(title: "Collections")
            ScrollView(.horizontal) {
                LazyHStack(spacing: TVMetrics.cardGap) {
                    ForEach(visibleCollections) { route in
                        PosterCard_tvOS(
                            title: route.collection.title,
                            subtitle: route.collection.childCount.map { "\($0) title\($0 == 1 ? "" : "s")" },
                            imageURL: (route.collection.thumbPath ?? route.collection.artPath)
                                .flatMap { route.provider.imageURL(path: $0, width: 480, height: 720) }
                        ) {
                            onOpenCollection(route)
                        }
                    }
                }
                .padding(.vertical, 24)
            }
            .scrollClipDisabled()
        }
        .padding(.top, 16)
    }

    @ViewBuilder
    private func libraryCard(_ entry: LibraryRoute_tvOS) -> some View {
        let artPath = entry.library.artPath ?? entry.library.thumbPath
        let imageURL = artPath.flatMap { entry.provider.imageURL(path: $0, width: 640, height: 360) }
        let sourceName = sources.first(where: { $0.id == entry.provider.connectionId })?.name
        let usesFallback = imageURL == nil

        ZStack(alignment: .bottomLeading) {
            RemoteImage_tvOS(url: imageURL) {
                libraryFallback(entry.library.kind)
            }
            .frame(width: 360, height: 230)
            .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.2), .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.library.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(hexValue: 0xF6DEAA))
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(librarySecondaryLine(entry.library, sourceName: sourceName))
                    .font(.caption)
                    .foregroundStyle(Color(hexValue: 0xF6DEAA).opacity(0.8))
                    .lineLimit(1)
            }
            .padding(18)

            if usesFallback {
                Image(systemName: entry.library.kind.systemImage)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .frame(width: 360, height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .dvdCase(cornerRadius: 16)
        .posterFocusRim(cornerRadius: 16)
    }

    private func libraryFallback(_ kind: PlexLibraryKind) -> some View {
        LinearGradient(
            colors: [hearth.bgElevated, hearth.bgSunken],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func librarySecondaryLine(_ library: PlexLibrary, sourceName: String?) -> String {
        var parts: [String] = [library.kind.displayName]
        if sourceFilter == nil, sources.count > 1, let sourceName {
            parts.append(sourceName)
        }
        return parts.joined(separator: "  ·  ")
    }
}

struct LibraryGridView_tvOS: View {
    @Environment(\.hearth) private var hearth
    let library: PlexLibrary
    let provider: MediaProvider
    let onOpenDetail: (DetailRoute_tvOS) -> Void

    @State private var vm = LibraryViewModel()

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 28)]

    init(
        library: PlexLibrary,
        provider: MediaProvider,
        onOpenDetail: @escaping (DetailRoute_tvOS) -> Void = { _ in }
    ) {
        self.library = library
        self.provider = provider
        self.onOpenDetail = onOpenDetail
    }

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        header

                        controlBar
                        activeFilterSummary
                        content
                    }
                    .padding(.horizontal, 72)
                    .padding(.top, 118)
                    .padding(.bottom, 90)
                }
                .overlay(alignment: .trailing) {
                    if showJumpStrip {
                        AZJumpStrip_tvOS(letters: availableLetters) { letter in
                            if let id = firstItemID(for: letter) {
                                withAnimation(.easeOut(duration: 0.25)) {
                                    proxy.scrollTo(id, anchor: .top)
                                }
                            }
                        }
                        .padding(.trailing, 16)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            restorePreferences()
            await vm.load(library: library, provider: provider)
        }
        .onChange(of: vm.sort) { _, _ in persistPreferences() }
        .onChange(of: vm.sortDirection) { _, _ in persistPreferences() }
        .onChange(of: vm.isListMode) { _, _ in persistPreferences() }
    }


    private var showJumpStrip: Bool {
        vm.sort == .title && vm.filteredItems.count > 30
    }

    private var availableLetters: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in vm.filteredItems {
            let letter = jumpLetter(for: item.title)
            if seen.insert(letter).inserted { out.append(letter) }
        }
        return out.sorted { lhs, rhs in
            if lhs == "#" { return true }
            if rhs == "#" { return false }
            return lhs < rhs
        }
    }

    private func firstItemID(for letter: String) -> String? {
        vm.filteredItems.first { jumpLetter(for: $0.title) == letter }?.id
    }

    private func jumpLetter(for title: String) -> String {
        guard let first = title.first(where: { $0.isLetter || $0.isNumber }) else { return "#" }
        return first.isLetter ? String(first).uppercased() : "#"
    }


    private func prefKey(_ suffix: String) -> String { "enveplex.lib.\(library.id).\(suffix)" }

    private func restorePreferences() {
        let d = UserDefaults.standard
        if let raw = d.string(forKey: prefKey("sort")), let s = PlexLibrarySort(rawValue: raw) { vm.sort = s }
        if let raw = d.string(forKey: prefKey("dir")), let dir = PlexSortDirection(rawValue: raw) { vm.sortDirection = dir }
        vm.isListMode = d.bool(forKey: prefKey("list"))
    }

    private func persistPreferences() {
        let d = UserDefaults.standard
        d.set(vm.sort.rawValue, forKey: prefKey("sort"))
        d.set(vm.sortDirection.rawValue, forKey: prefKey("dir"))
        d.set(vm.isListMode, forKey: prefKey("list"))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(library.title)
                .font(.hearthDisplay(62))
                .lineLimit(1)

            Text(librarySubtitle)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private var librarySubtitle: String {
        let count = hasActiveFilters ? vm.filteredItems.count : (library.itemCount ?? vm.filteredItems.count)
        let itemLabel = "\(count) \(count == 1 ? "title" : "titles")"
        let activeFilters = [
            vm.watchedFilter == .all ? nil : vm.watchedFilter.label,
            vm.decadeFilter == .all ? nil : vm.decadeFilter.label,
            vm.selectedGenres.isEmpty ? nil : "\(vm.selectedGenres.count) genre\(vm.selectedGenres.count == 1 ? "" : "s")"
        ].compactMap { $0 }
        var parts = [library.kind.displayName]
        parts.append(itemLabel)
        parts.append(contentsOf: activeFilters)
        return parts.joined(separator: "  ·  ")
    }

    private var hasActiveFilters: Bool {
        vm.watchedFilter != .all || vm.decadeFilter != .all || !vm.selectedGenres.isEmpty
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.items.isEmpty {
            ProgressView()
                .scaleEffect(1.6)
                .frame(maxWidth: .infinity, minHeight: 420)
        } else if let error = vm.errorText {
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(.yellow)
                Text(error)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 860)
                Button("Retry") { Task { await vm.load(library: library, provider: provider) } }
                    .buttonStyle(.envePrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 420)
            .focusSection()
        } else if vm.filteredItems.isEmpty {
            VStack(spacing: 18) {
                Text(hasActiveFilters ? "No titles match these filters" : "Nothing here yet.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                if hasActiveFilters {
                    Button("Clear Filters") {
                        vm.watchedFilter = .all
                        vm.decadeFilter = .all
                        Task { await vm.clearGenres() }
                    }
                    .buttonStyle(.envePrimary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 420)
            .focusSection()
        } else if vm.isListMode {
            LazyVStack(spacing: 16) {
                ForEach(vm.filteredItems) { item in
                    Button {
                        onOpenDetail(DetailRoute_tvOS(item: item, provider: provider))
                    } label: {
                        libraryListRow(item)
                    }
                    .buttonStyle(.tvRow)
                    .id(item.id)
                }
            }
            .frame(maxWidth: 1180)
            .padding(.top, 8)
        } else {
            LazyVGrid(columns: columns, spacing: 46) {
                ForEach(vm.filteredItems) { item in
                    PosterCard_tvOS(
                        title: item.title,
                        subtitle: item.subtitle,
                        imageURL: vm.imageURL(path: item.thumbnailKey),
                        progress: item.progressFraction,
                        watched: item.isWatched,
                        onToggleWatched: { Task { await vm.toggleWatched(item: item) } }
                    ) {
                        onOpenDetail(DetailRoute_tvOS(item: item, provider: provider))
                    }
                    .id(item.id)
                }
            }
            .padding(.top, 8)
        }
    }

    private var controlBar: some View {
        HStack(spacing: 14) {
            Menu {
                ForEach(PlexLibrarySort.options(for: library.kind)) { option in
                    Button {
                        Task { await vm.applySort(option) }
                    } label: {
                        if vm.sort == option { Label(option.displayName, systemImage: "checkmark") }
                        else { Text(option.displayName) }
                    }
                }
            } label: {
                controlLabel(icon: "arrow.up.arrow.down", text: vm.sort.displayName)
            }
            .buttonStyle(.enveSecondary)

            Button {
                Task { await vm.applySort(vm.sort, direction: vm.sortDirection == .ascending ? .descending : .ascending) }
            } label: {
                controlLabel(icon: vm.sortDirection.symbol, text: vm.sortDirection == .ascending ? "Asc" : "Desc")
            }
            .buttonStyle(.enveSecondary)

            Menu {
                ForEach(WatchedFilter.allCases, id: \.self) { filter in
                    Button {
                        vm.watchedFilter = filter
                    } label: {
                        if vm.watchedFilter == filter { Label(filter.label, systemImage: "checkmark") }
                        else { Text(filter.label) }
                    }
                }
            } label: {
                controlLabel(icon: "eye", text: vm.watchedFilter.label)
            }
            .buttonStyle(.enveSecondary)

            if !vm.genres.isEmpty {
                Menu {
                    Button {
                        Task { await vm.clearGenres() }
                    } label: {
                        if vm.selectedGenres.isEmpty { Label("All Genres", systemImage: "checkmark") }
                        else { Text("All Genres") }
                    }
                    ForEach(vm.genres) { genre in
                        Button {
                            Task { await vm.toggleGenre(genre) }
                        } label: {
                            if vm.selectedGenres.contains(genre.key) { Label(genre.title, systemImage: "checkmark") }
                            else { Text(genre.title) }
                        }
                    }
                } label: {
                    controlLabel(icon: "theatermasks", text: vm.selectedGenres.isEmpty ? "Genres" : "\(vm.selectedGenres.count) Genre\(vm.selectedGenres.count == 1 ? "" : "s")")
                }
                .buttonStyle(.enveSecondary)
            }

            Menu {
                ForEach(DecadeFilter.allCases, id: \.self) { decade in
                    Button {
                        vm.decadeFilter = decade
                    } label: {
                        if vm.decadeFilter == decade { Label(decade.label, systemImage: "checkmark") }
                        else { Text(decade.label) }
                    }
                }
            } label: {
                controlLabel(icon: "calendar", text: vm.decadeFilter == .all ? "Year" : vm.decadeFilter.label)
            }
            .buttonStyle(.enveSecondary)

            Button {
                vm.isListMode.toggle()
            } label: {
                controlLabel(icon: vm.isListMode ? "square.grid.2x2" : "list.bullet", text: vm.isListMode ? "Grid" : "List")
            }
            .buttonStyle(.enveSecondary)

            Spacer()
        }
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var activeFilterSummary: some View {
        let filters = activeFilterParts
        if !filters.isEmpty {
            Text(filters.joined(separator: "  ·  "))
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var activeFilterParts: [String] {
        var parts: [String] = []
        if vm.watchedFilter != .all { parts.append(vm.watchedFilter.label) }
        if vm.decadeFilter != .all { parts.append(vm.decadeFilter.label) }
        if !vm.selectedGenres.isEmpty { parts.append("\(vm.selectedGenres.count) genre\(vm.selectedGenres.count == 1 ? "" : "s")") }
        return parts
    }

    private func controlLabel(icon: String, text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.headline)
            .lineLimit(1)
            .frame(minWidth: 132, minHeight: 26)
    }

    private func libraryListRow(_ item: PlexHubItem) -> some View {
        HStack(spacing: 22) {
            RemoteImage_tvOS(url: vm.imageURL(path: item.thumbnailKey, width: 360, height: 540)) {
                ZStack {
                    hearth.bgElevated
                    Image(systemName: library.kind.systemImage)
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 108, height: 162)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text(item.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Text(listMetadata(for: item))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if item.isWatched {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white, ThemeManager.shared.themeColor)
            }

            Image(systemName: "chevron.right")
                .font(.headline.weight(.bold))
                .foregroundStyle(hearth.textSecondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 194, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func listMetadata(for item: PlexHubItem) -> String {
        var parts: [String] = []
        if let year = item.year.map(String.init) {
            parts.append(year)
        }
        if let subtitle = item.subtitle, !subtitle.isEmpty, !parts.contains(subtitle) {
            parts.append(subtitle)
        }
        let genres = item.genres.prefix(3).joined(separator: ", ")
        if !genres.isEmpty {
            parts.append(genres)
        }
        return parts.joined(separator: "  ·  ")
    }
}

struct SourceFilterRow_tvOS: View {
    let sources: [(id: UUID, name: String)]
    @Binding var selection: UUID?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                chip(label: "All", isSelected: selection == nil) { selection = nil }
                ForEach(sources, id: \.id) { source in
                    chip(label: source.name, isSelected: selection == source.id) { selection = source.id }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    private func chip(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.headline)
        }
        .buttonStyle(isSelected ? .envePrimary : .enveSecondary)
    }
}

struct AZJumpStrip_tvOS: View {
    let letters: [String]
    let onSelect: (String) -> Void

    @Environment(\.hearth) private var hearth

    var body: some View {
        VStack(spacing: 2) {
            ForEach(letters, id: \.self) { letter in
                Button { onSelect(letter) } label: {
                    Text(letter)
                        .font(.hearthUI(18, weight: .bold))
                        .frame(width: 46, height: 34)
                }
                .buttonStyle(JumpLetterButtonStyle())
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 4)
        .background(hearth.bg.opacity(0.6), in: Capsule())
        .overlay { Capsule().stroke(hearth.hairline, lineWidth: 1) }
        .focusSection()
    }
}

private struct JumpLetterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        JumpLetterBody(label: configuration.label)
    }
}

private struct JumpLetterBody: View {
    let label: ButtonStyleConfiguration.Label
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    var body: some View {
        label
            .foregroundStyle(isFocused ? AnyShapeStyle(hearth.readableOnEmber) : AnyShapeStyle(hearth.textSecondary))
            .background { Circle().fill(isFocused ? hearth.ember : .clear) }
            .scaleEffect(isFocused ? 1.25 : 1)
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}
