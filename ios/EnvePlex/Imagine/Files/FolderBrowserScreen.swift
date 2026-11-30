import SwiftUI

/// Recursive folder browser for a file-style connection. Same contracts as the
/// old FolderBrowserView: listRoot/listFolder via FileBrowserProvider,
/// directories push, files resolve to a PlaybackSource and play full screen.
struct FolderBrowserScreen: View {
    let connection: ServerConnection

    // Non-nil for pushed folders; the root browses the connection itself.
    var folder: RemoteNode?

    @State private var nodes: [RemoteNode] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var playingSource: IdentifiedSource?

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset
    @Environment(\.dismiss) private var dismiss

    private var provider: FileBrowserProvider? {
        ProviderRegistry.shared.fileProvider(for: connection)
    }

    var body: some View {
        ZStack {
            marquee.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                if isLoading {
                    ProgressView()
                        .tint(marquee.ember)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorText {
                    errorState(errorText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if nodes.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    nodeList
                }
            }
            .marqueeReadable()
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .marqueeSwipeBack()
        .task { await load() }
        .refreshable { await load() }
        .curtainCover(item: $playingSource) { item in
            FilePlayerScreen(source: item.source, title: item.title)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                GlyphButton(systemImage: "chevron.left", label: "Back") { dismiss() }
                Spacer()
            }
            Text(folder?.name ?? connection.name)
                .font(.marqueeDisplay(24))
                .foregroundStyle(marquee.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private var nodeList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(nodes) { node in
                    if node.isDirectory {
                        NavigationLink {
                            FolderBrowserScreen(connection: connection, folder: node)
                        } label: {
                            row(node, glyph: "folder.fill")
                        }
                        .buttonStyle(PressableStyle())
                    } else {
                        Button {
                            Task { await play(node) }
                        } label: {
                            row(node, glyph: "play.rectangle.fill")
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, bottomBarInset + 16)
        }
    }

    private func row(_ node: RemoteNode, glyph: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: glyph)
                .font(.marqueeUI(16, weight: .medium))
                .foregroundStyle(marquee.ember)
                .frame(width: 28)
            Text(node.name)
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.text)
                .lineLimit(1)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if node.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.marqueeUI(12, weight: .semibold))
                    .foregroundStyle(marquee.textTertiary)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 24)
        .contentShape(Rectangle())
    }

    private func errorState(_ message: String) -> some View {
        MarqueeEmpty(
            glyph: "exclamationmark.triangle",
            title: "Couldn't Load Folder",
            line: message,
            actionTitle: "Retry",
            action: { Task { await load() } }
        )
    }

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "folder",
            title: "Empty Folder",
            line: "There's nothing in this folder."
        )
    }

    private func load() async {
        guard let provider else { errorText = "Provider unavailable."; isLoading = false; return }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            if let folder {
                nodes = try await provider.listFolder(folder)
            } else {
                nodes = try await provider.listRoot()
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func play(_ node: RemoteNode) async {
        guard let provider else { return }
        do {
            let source = try await provider.resolvePlayable(node)
            playingSource = IdentifiedSource(source: source, title: node.name)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
