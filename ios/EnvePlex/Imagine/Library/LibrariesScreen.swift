import SwiftUI

struct LibrariesScreen: View {
    @State private var allLibraries: [PlexLibrary] = []
    @State private var allCollections: [CollectionEntry] = []
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var ownerByLibraryID: [String: MediaProvider] = [:]
    @State private var unsupportedPrompt: UnsupportedLibraryPrompt?
    @State private var selectedProviderID: UUID? = nil
    @State private var filterProviders: [(id: UUID, name: String)] = []
    @State private var showAddSource = false
    @State private var showSettings = false
    @State private var showProfileSwitcher = false
    @StateObject private var profileVM = SettingsViewModel()
    @State private var scanResult: ScanAlert?
    @State private var loadGeneration = 0
    @State private var catalogProgressByProvider: [UUID: MediaCatalogProgress] = [:]

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset

    private var libraries: [PlexLibrary] {
        guard let id = selectedProviderID else { return allLibraries }
        return allLibraries.filter { ownerByLibraryID[$0.id]?.connectionId == id }
    }

    private var collections: [CollectionEntry] {
        guard let id = selectedProviderID else { return allCollections }
        return allCollections.filter { $0.provider.connectionId == id }
    }

    private var activeProviders: [MediaProvider] {
        ConnectionStore.shared.mediaSourceConnections.compactMap {
            ProviderRegistry.shared.mediaProvider(for: $0)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()

                VStack(spacing: 0) {
                    header
                    if isLoading && libraries.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView().tint(marquee.ember)
                            if !catalogProgressByProvider.isEmpty {
                                let folders = catalogProgressByProvider.values.reduce(0) { $0 + $1.scannedFolders }
                                let videos = catalogProgressByProvider.values.reduce(0) { $0 + $1.discoveredItems }
                                Text("Scanning \(folders) \(folders == 1 ? "folder" : "folders") · \(videos) \(videos == 1 ? "video" : "videos") found")
                                    .font(.marqueeUI(14))
                                    .foregroundStyle(marquee.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if libraries.isEmpty && loadFailed {
                        serverUnreachableState
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if libraries.isEmpty {
                        emptyState
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        libraryList
                    }
                }
                .marqueeReadable()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showSettings) { SettingsScreen() }
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .connectionsChanged)) { _ in
                profileVM.reloadActiveProfile()
                Task { await load(clearExisting: true) }
            }
        }
        .alert(item: $unsupportedPrompt) { prompt in
            Alert(
                title: Text(prompt.title),
                message: Text(prompt.message),
                dismissButton: .default(Text("Got it"))
            )
        }
        .alert(item: $scanResult) { result in
            Alert(title: Text(result.title), message: Text(result.message), dismissButton: .default(Text("OK")))
        }
        .sheet(isPresented: $showAddSource) {
            AddSourceScreen()
        }
        .sheet(isPresented: $showProfileSwitcher) {
            UserSwitcherScreen(vm: profileVM)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Libraries")
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
            Spacer()
            if activeProviders.contains(where: { $0.supportsServerScan }) {
                Menu {
                    Button {
                        scanAllLibraries()
                    } label: {
                        Label("Scan All Libraries", systemImage: "arrow.clockwise")
                    }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.marqueeUI(17, weight: .semibold))
                        .foregroundStyle(marquee.text)
                        .frame(width: 44, height: 44)
                        .background {
                            MarqueeChrome(
                                shape: .circle,
                                fill: marquee.bgElevated,
                                stroke: marquee.hairline,
                                tint: marquee.bgElevated
                            )
                        }
                }
                .accessibilityLabel("Scan Libraries on Server")
            }
            if profileVM.isPlexAuthenticated {
                QuickProfileButton(vm: profileVM) {
                    showProfileSwitcher = true
                }
            }
            GlyphButton(systemImage: "gearshape", label: "Settings") {
                showSettings = true
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var libraryList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !filterProviders.isEmpty {
                    sourceFilterChips
                        .padding(.bottom, 6)
                }
                ForEach(libraries) { lib in
                    libraryRow(for: lib)
                        .padding(.horizontal, 24)
                        .contextMenu { scanMenu(for: lib) }
                }
                if !collections.isEmpty {
                    Overline("Collections")
                        .padding(.horizontal, 24)
                        .padding(.top, 18)
                    ForEach(collections) { entry in
                        NavigationLink(destination: CollectionGridScreen(collection: entry.collection, provider: entry.provider)) {
                            collectionRowContent(entry.collection)
                        }
                        .buttonStyle(PressableStyle())
                        .padding(.horizontal, 24)
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, bottomBarInset + 16)
        }
        .refreshable { await load() }
    }

    private var sourceFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                MarqueeChip(title: "All", isSelected: selectedProviderID == nil) {
                    selectedProviderID = nil
                }
                ForEach(filterProviders, id: \.id) { entry in
                    MarqueeChip(title: entry.name, isSelected: selectedProviderID == entry.id) {
                        selectedProviderID = entry.id
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }

    @ViewBuilder
    private func libraryRow(for lib: PlexLibrary) -> some View {
        let provider = ownerByLibraryID[lib.id]
        let isPlexSource = provider is PlexMediaProvider
        let showsRedirectAlert = isPlexSource && !lib.isVideo

        if showsRedirectAlert {
            Button {
                unsupportedPrompt = UnsupportedLibraryPrompt(library: lib)
            } label: {
                libraryRowContent(lib)
            }
            .buttonStyle(PressableStyle())
        } else {
            NavigationLink(destination: LibraryGridScreen(library: lib, provider: provider)) {
                libraryRowContent(lib)
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func libraryRowContent(_ lib: PlexLibrary) -> some View {
        rowCard(
            glyph: lib.kind.systemImage,
            title: lib.title,
            caption: lib.itemCount.map { "\($0) \(itemNoun(for: lib))" }
        )
    }

    private func collectionRowContent(_ collection: MediaCollection) -> some View {
        rowCard(
            glyph: "rectangle.stack",
            title: collection.title,
            caption: collection.childCount.map { "\($0) items" }
        )
    }

    private func rowCard(glyph: String, title: String, caption: String?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: glyph)
                .font(.marqueeUI(18, weight: .medium))
                .foregroundStyle(marquee.ember)
                .frame(width: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.marqueeUI(16, weight: .medium))
                    .foregroundStyle(marquee.text)
                    .lineLimit(1)
                if let caption {
                    Text(caption)
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.marqueeUI(12, weight: .semibold))
                .foregroundStyle(marquee.textTertiary)
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 16)
        .background {
            MarqueeChrome(
                shape: .rounded(Marquee.radiusInner),
                fill: marquee.bgElevated,
                stroke: marquee.hairline,
                tint: marquee.bgElevated
            )
        }
    }

    private func itemNoun(for lib: PlexLibrary) -> String {
        switch lib.kind {
        case .show:  return "shows"
        case .music: return lib.looksLikeAudiobooks ? "books" : "artists"
        case .photo: return "photos"
        case .movie: return "items"
        }
    }

    private var serverUnreachableState: some View {
        MarqueeEmpty(
            glyph: "exclamationmark.triangle",
            title: "Can't Reach Server",
            line: "Enve couldn't connect to your server. Check that it's online and reachable on your network.",
            actionTitle: "Retry",
            action: { Task { await load() } }
        )
    }

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "square.grid.2x2",
            title: "No Libraries",
            line: "No libraries found on the connected server.",
            actionTitle: "Add Source",
            action: { showAddSource = true }
        )
    }

    @ViewBuilder
    private func scanMenu(for lib: PlexLibrary) -> some View {
        if ownerByLibraryID[lib.id]?.supportsServerScan == true {
            Button {
                scanLibrary(lib)
            } label: {
                Label("Scan Library", systemImage: "arrow.clockwise")
            }
            Button {
                scanAllLibraries()
            } label: {
                Label("Scan All Libraries", systemImage: "arrow.triangle.2.circlepath")
            }
        }
    }

    private func scanLibrary(_ lib: PlexLibrary) {
        guard let provider = ownerByLibraryID[lib.id] else { return }
        Task {
            do {
                try await provider.refreshLibrary(libraryID: lib.id)
                scanResult = ScanAlert(title: "Scan Started", message: "“\(lib.title)” is rescanning on the server.")
            } catch {
                scanResult = ScanAlert(title: "Scan Failed", message: LibraryScanError.message(error))
            }
        }
    }

    private func scanAllLibraries() {
        let provs = activeProviders.filter { $0.supportsServerScan }
        guard !provs.isEmpty else { return }
        Task {
            var failed = false
            for p in provs {
                do { try await p.refreshAllLibraries() } catch { failed = true }
            }
            scanResult = failed
                ? ScanAlert(title: "Scan Failed", message: "A server couldn’t start a scan — this may require an admin account.")
                : ScanAlert(title: "Scan Started", message: "All libraries are rescanning on their servers.")
        }
    }

    #if DEBUG
    private static var debugHideLibraryTitle: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-imagineHideLibrary"), args.indices.contains(index + 1) else {
            return nil
        }
        return args[index + 1]
    }
    #endif

    private func load(clearExisting: Bool = false) async {
        loadGeneration &+= 1
        let generation = loadGeneration
        if clearExisting {
            allLibraries = []
            allCollections = []
            ownerByLibraryID = [:]
            filterProviders = []
            loadFailed = false
        }

        let provs = activeProviders
        guard !provs.isEmpty else {
            allLibraries = []
            allCollections = []
            filterProviders = []
            loadFailed = false
            isLoading = false
            return
        }
        if let selectedProviderID,
           !provs.contains(where: { $0.connectionId == selectedProviderID }) {
            self.selectedProviderID = nil
        }
        isLoading = true
        defer {
            if generation == loadGeneration {
                isLoading = false
            }
        }
        var merged: [PlexLibrary] = []
        var owner: [String: MediaProvider] = [:]
        var collectionEntries: [CollectionEntry] = []
        var fetchFailed = false
        for p in provs {
            guard generation == loadGeneration else { return }
            do {
                let fetched = try await fetchLibraries(from: p, generation: generation)
                guard generation == loadGeneration else { return }
                #if DEBUG
                // `-imagineHideLibrary <title>`: hide a library through the real
                // store so headless simctl runs exercise the visibility pipeline.
                if let title = Self.debugHideLibraryTitle,
                   let match = fetched.first(where: { $0.title == title }),
                   !LibraryVisibilityStore.shared.isHidden(connectionID: p.connectionId, libraryID: match.id) {
                    LibraryVisibilityStore.shared.setHidden(true, connectionID: p.connectionId, libraryID: match.id)
                }
                #endif
                let libs = fetched.filter {
                    !LibraryVisibilityStore.shared.isHidden(connectionID: p.connectionId, libraryID: $0.id)
                }
                for l in libs where owner[l.id] == nil {
                    owner[l.id] = p
                    merged.append(l)
                }
            } catch {
                fetchFailed = true
            }
            guard generation == loadGeneration else { return }
            if let cols = try? await p.fetchCollections(limit: 100) {
                guard generation == loadGeneration else { return }
                collectionEntries.append(contentsOf: cols.map { CollectionEntry(collection: $0, provider: p) })
            }
        }
        guard generation == loadGeneration else { return }
        ownerByLibraryID = owner
        allLibraries = merged
        allCollections = collectionEntries
        // Distinguish an unreachable server from a genuinely empty account.
        loadFailed = fetchFailed && merged.isEmpty
        let connections = ConnectionStore.shared.mediaSourceConnections
        filterProviders = provs.count > 1 ? provs.compactMap { p in
            connections.first { $0.id == p.connectionId }.map { (id: p.connectionId, name: $0.name) }
        } : []
    }

    private func fetchLibraries(from provider: MediaProvider, generation: Int) async throws -> [PlexLibrary] {
        let progressTask = Task { @MainActor in
            for await progress in provider.catalogProgressUpdates() {
                guard !Task.isCancelled, generation == loadGeneration else { return }
                if let progress, progress.isScanning {
                    catalogProgressByProvider[provider.connectionId] = progress
                } else {
                    catalogProgressByProvider.removeValue(forKey: provider.connectionId)
                }
            }
        }
        defer {
            progressTask.cancel()
            catalogProgressByProvider.removeValue(forKey: provider.connectionId)
        }
        return try await provider.fetchLibraries()
    }
}
