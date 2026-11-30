import SwiftUI

struct SearchView_tvOS: View {
    let onOpenDetail: (DetailRoute_tvOS) -> Void
    let isActive: Bool
    let onReturnToTabs: () -> Void

    @State private var vm = SearchViewModel()
    @FocusState private var isSearchFocused: Bool
    @Environment(\.hearth) private var hearth

    init(
        isActive: Bool = true,
        onReturnToTabs: @escaping () -> Void = {},
        onOpenDetail: @escaping (DetailRoute_tvOS) -> Void = { _ in }
    ) {
        self.isActive = isActive
        self.onReturnToTabs = onReturnToTabs
        self.onOpenDetail = onOpenDetail
    }

    private let columns = [GridItem(.adaptive(minimum: 280, maximum: 300), spacing: 36)]

    var body: some View {
        TVScreen(
            title: "Search",
            accessory: {
                if !vm.results.isEmpty && !vm.query.isEmpty {
                    Text("\(vm.results.count) result\(vm.results.count == 1 ? "" : "s")")
                        .font(.hearthUI(20, weight: .medium))
                        .foregroundStyle(hearth.textSecondary)
                        .monospacedDigit()
                }
            }
        ) {
            searchField
            stateArea
        }
        .onChange(of: vm.query) { _, _ in vm.onQueryChange() }
        .onReceive(NotificationCenter.default.publisher(for: .connectionsChanged)) { _ in
            vm.reloadAfterConnectionChange()
        }
        .onChange(of: isActive) { _, active in
            if !active { isSearchFocused = false }
        }
        .onDisappear { isSearchFocused = false }
        .onExitCommand {
            isSearchFocused = false
            onReturnToTabs()
        }
    }


    private var searchField: some View {
        HStack(spacing: 20) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(isSearchFocused ? hearth.ember : hearth.textSecondary)

            TextField(
                "Search movies & shows",
                text: $vm.query,
                prompt: Text("Search movies & shows").foregroundColor(hearth.textTertiary)
            )
            .textFieldStyle(.plain)
            .font(.hearthUI(28, weight: .medium))
            .foregroundStyle(hearth.text)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .focused($isSearchFocused)
            .accessibilityIdentifier("search.field")
            .onSubmit { Task { await vm.performSearch() } }
            .frame(height: 54)

            if !vm.query.isEmpty {
                Button {
                    vm.query = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 30, weight: .semibold))
                }
                .buttonStyle(SearchIconButtonStyle())
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: 1040)
        .frame(height: 92)
        .background(hearth.bgElevated, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(isSearchFocused ? hearth.ember : hearth.hairline, lineWidth: isSearchFocused ? 3 : 1)
        }
        .shadow(color: hearth.ember.opacity(isSearchFocused ? 0.3 : 0), radius: 22, y: 6)
        .animation(.easeOut(duration: 0.18), value: isSearchFocused)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }


    @ViewBuilder
    private var stateArea: some View {
        if vm.isLoading && vm.results.isEmpty {
            centeredState {
                ProgressView()
                    .controlSize(.large)
                    .tint(hearth.ember)
                Text("Searching")
                    .font(.hearthUI(22, weight: .medium))
                    .foregroundStyle(hearth.textSecondary)
            }
        } else if let error = vm.errorText {
            centeredState {
                stateGlyph("exclamationmark.triangle.fill", tint: .orange)
                Text("Search unavailable")
                    .font(.hearthDisplay(32))
                    .foregroundStyle(hearth.text)
                Text(error)
                    .font(.hearthUI(20))
                    .foregroundStyle(hearth.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 820)
                Button("Retry") { Task { await vm.performSearch() } }
                    .buttonStyle(.envePrimary)
            }
        } else if vm.results.isEmpty {
            if vm.query.isEmpty {
                idlePrompt
            } else {
                centeredState {
                    stateGlyph("magnifyingglass", tint: hearth.textTertiary)
                    Text("No results")
                        .font(.hearthDisplay(32))
                        .foregroundStyle(hearth.text)
                    Text("for \"\(vm.query)\"")
                        .font(.hearthUI(22))
                        .foregroundStyle(hearth.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 760)
                }
            }
        } else {
            resultsGrid
        }
    }

    private var idlePrompt: some View {
        centeredState {
            ZStack {
                Circle()
                    .fill(hearth.emberSoft)
                    .frame(width: 168, height: 168)
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 70, weight: .medium))
                    .foregroundStyle(hearth.ember)
            }
            Text("Find something to watch")
                .font(.hearthDisplay(34))
                .foregroundStyle(hearth.text)
        }
    }

    private var resultsGrid: some View {
        LazyVGrid(columns: columns, spacing: 46) {
            ForEach(vm.results) { item in
                PosterCard_tvOS(
                    title: item.title,
                    subtitle: item.subtitle,
                    imageURL: vm.imageURL(forItemID: item.id, path: item.thumbnailKey),
                    progress: item.progressFraction,
                    watched: item.isWatched,
                    onToggleWatched: { Task { await vm.toggleWatched(item: item) } }
                ) {
                    if let provider = vm.provider(forItemID: item.id) {
                        onOpenDetail(DetailRoute_tvOS(item: item, provider: provider))
                    }
                }
                .accessibilityIdentifier("search.result.\(item.id)")
            }
        }
        .padding(.top, 10)
    }


    private func stateGlyph(_ systemImage: String, tint: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 54, weight: .medium))
            .foregroundStyle(tint)
    }

    private func centeredState<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 18) { content() }
            .frame(maxWidth: .infinity, minHeight: 540, alignment: .center)
    }
}

private struct SearchIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SearchIconButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct SearchIconButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.hearth) private var hearth

    var body: some View {
        label
            .foregroundStyle(isFocused ? hearth.ember : hearth.textTertiary)
            .scaleEffect(isFocused ? 1.18 : (isPressed ? 0.94 : 1))
            .animation(.easeOut(duration: 0.14), value: isFocused)
    }
}
