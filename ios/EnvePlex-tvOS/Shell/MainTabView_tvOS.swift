import SwiftUI

enum AppRoute_tvOS: Hashable {
    case detail(DetailRoute_tvOS)
    case library(LibraryRoute_tvOS)
    case collection(CollectionRoute_tvOS)
    case folder(FolderRoute_tvOS)
    case addSource
}

struct MainTabView_tvOS: View {
    enum Tab: CaseIterable, Hashable, Identifiable {
        case home, libraries, search, files, settings

        var id: Self { self }

        var title: String {
            switch self {
            case .home:      return "Home"
            case .libraries: return "Libraries"
            case .search:    return "Search"
            case .files:     return "Files"
            case .settings:  return "Settings"
            }
        }

        var systemImage: String {
            switch self {
            case .home:      return "house.fill"
            case .libraries: return "square.grid.2x2.fill"
            case .search:    return "magnifyingglass"
            case .files:     return "folder.fill"
            case .settings:  return "gearshape.fill"
            }
        }
    }

    @Environment(\.hearth) private var hearth
    @State private var selection: Tab = .home
    @State private var path: [AppRoute_tvOS] = []
    @State private var playerVM = VideoPlayerViewModel.shared
    // Keep visited tabs mounted to retain scroll position and view state.
    @State private var visited: Set<Tab> = [.home]
    @FocusState private var focusedTab: Tab?

    var body: some View {
        ZStack {
            NavigationStack(path: $path) {
                ZStack(alignment: .top) {
                    DynamicBackground_tvOS().ignoresSafeArea()

                    tabStack
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .environment(\.tvContentTopInset, 24)
                        .safeAreaInset(edge: .top, spacing: 0) {
                            HStack(spacing: 0) {
                                tabRail
                                Spacer(minLength: 0)
                                EnveLogoMark_tvOS()
                            }
                            .padding(.top, 28)
                            .padding(.bottom, 20)
                            .padding(.leading, 56)
                            .padding(.trailing, 64)
                            .frame(maxWidth: .infinity)
                            .background(hearth.bg)
                            .focusSection()
                        }
                }
                // tvOS delivers Menu here only when attached to the focusable navigation root.
                .onExitCommand { handleExitCommand() }
                .navigationDestination(for: AppRoute_tvOS.self) { route in
                    switch route {
                    case .detail(let detail):
                        MediaDetailView_tvOS(route: detail, onOpenDetail: openDetail, onClose: popRoute)
                    case .library(let library):
                        LibraryGridView_tvOS(
                            library: library.library,
                            provider: library.provider,
                            onOpenDetail: openDetail
                        )
                        .onExitCommand { popRoute() }
                    case .collection(let collection):
                        CollectionGridView_tvOS(route: collection, onOpenDetail: openDetail)
                            .onExitCommand { popRoute() }
                    case .folder(let folder):
                        FolderBrowserView_tvOS(route: folder, onOpenFolder: openFolder)
                            .onExitCommand { popRoute() }
                    case .addSource:
                        AddSourceView_tvOS()
                            .onExitCommand { popRoute() }
                    }
                }
                .defaultFocus($focusedTab, selection)
                .onAppear {
                    focusedTab = selection
                }
            }
            .disabled(playerVM.isPresented)
            .allowsHitTesting(!playerVM.isPresented)
            .accessibilityHidden(playerVM.isPresented)

            if playerVM.isPresented {
                VideoPlayerView_tvOS()
                    .ignoresSafeArea()
                    .zIndex(10)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: playerVM.isPresented)
        .onReceive(NotificationCenter.default.publisher(for: .plexProfileChanged)) { _ in
            path.removeAll()
            visited = [.home]
            selection = .home
            focusedTab = .home
            Task { await HomeViewModel.shared.load() }
        }
    }

    private var tabRail: some View {
        HStack(spacing: 8) {
            ForEach(Tab.allCases) { tab in
                Button {
                    select(tab)
                } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                        .font(.headline)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.enveTab(isSelected: selection == tab, isFocused: focusedTab == tab))
                .focused($focusedTab, equals: tab)
            }
        }
        .padding(8)
        .enveGlass(in: Capsule())
        .focusSection()
    }

    // Inactive tabs stay mounted but cannot receive focus.
    private var tabStack: some View {
        ZStack {
            ForEach(Tab.allCases) { tab in
                if visited.contains(tab) {
                    tabContent(tab)
                        .opacity(selection == tab ? 1 : 0)
                        .disabled(selection != tab)
                        .allowsHitTesting(selection == tab)
                        .accessibilityHidden(selection != tab)
                        .zIndex(selection == tab ? 1 : 0)
                }
            }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: Tab) -> some View {
        switch tab {
        case .home:
            HomeView_tvOS(
                onOpenDetail: openDetail,
                onOpenLibrary: openLibrary
            )
        case .libraries:
            LibrariesView_tvOS(onOpenLibrary: openLibrary, onOpenCollection: openCollection)
        case .search:
            SearchView_tvOS(
                isActive: selection == tab,
                onReturnToTabs: {
                    focusedTab = nil
                    Task {
                        await Task.yield()
                        focusedTab = .search
                    }
                },
                onOpenDetail: openDetail
            )
        case .files:
            FilesView_tvOS(onOpenFolder: openFolder, onOpenAddSource: openAddSource)
        case .settings:
            SettingsView_tvOS(onOpenAddSource: openAddSource)
        }
    }

    private func select(_ tab: Tab) {
        guard selection != tab else { return }
        visited.insert(tab)
        selection = tab
        focusedTab = tab
        path.removeAll()
    }

    private func openDetail(_ route: DetailRoute_tvOS) {
        path.append(.detail(route))
    }

    private func openLibrary(_ route: LibraryRoute_tvOS) {
        path.append(.library(route))
    }

    private func openCollection(_ route: CollectionRoute_tvOS) {
        path.append(.collection(route))
    }

    private func openFolder(_ route: FolderRoute_tvOS) {
        path.append(.folder(route))
    }

    private func openAddSource() {
        path.append(.addSource)
    }

    private func popRoute() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    // Consume Menu at the shell; pushed routes handle their own back action.
    private func handleExitCommand() {
        if !path.isEmpty {
            path.removeLast()
        } else if focusedTab == nil {
            focusedTab = selection
        }
    }
}
