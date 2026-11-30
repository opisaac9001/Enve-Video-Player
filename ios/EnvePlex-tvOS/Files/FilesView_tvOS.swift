import SwiftUI

struct FolderRoute_tvOS: Identifiable, Hashable {
    let connection: ServerConnection
    let node: RemoteNode?

    var id: String { "\(connection.id)#\(node?.id ?? "root")" }
    var title: String { node?.name ?? connection.name }

    static func == (lhs: FolderRoute_tvOS, rhs: FolderRoute_tvOS) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct FilesView_tvOS: View {
    let onOpenFolder: (FolderRoute_tvOS) -> Void
    let onOpenAddSource: () -> Void

    @State private var store = ConnectionStore.shared
    @Environment(\.hearth) private var hearth

    init(
        onOpenFolder: @escaping (FolderRoute_tvOS) -> Void = { _ in },
        onOpenAddSource: @escaping () -> Void = {}
    ) {
        self.onOpenFolder = onOpenFolder
        self.onOpenAddSource = onOpenAddSource
    }

    private let columns = [GridItem(.adaptive(minimum: 360), spacing: 40)]

    var body: some View {
        TVScreen(title: "Files") {
            if store.fileBrowserConnections.isEmpty {
                emptyState
            } else {
                Text("Browse folders and play files directly from your storage sources.")
                    .font(.tvBody)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: columns, spacing: 40) {
                    ForEach(store.fileBrowserConnections) { connection in
                        Button {
                            onOpenFolder(FolderRoute_tvOS(connection: connection, node: nil))
                        } label: {
                            sourceCard(connection)
                        }
                        .buttonStyle(.posterFocus)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack {
                Circle()
                    .fill(hearth.emberSoft)
                    .frame(width: 132, height: 132)
                Image(systemName: "folder")
                    .font(.system(size: 56, weight: .medium))
                    .foregroundStyle(hearth.ember)
            }
            Text("No storage sources yet")
                .font(.hearthDisplay(34))
            Text("Connect WebDAV, TorBox, or Premiumize to browse folders and play files directly.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 860, alignment: .leading)
            Button {
                onOpenAddSource()
            } label: {
                Label("Add a source", systemImage: "plus.circle")
            }
            .buttonStyle(.envePrimary)
            .padding(.top, 6)
        }
        .padding(.top, 30)
    }

    private func sourceCard(_ connection: ServerConnection) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(hearth.emberSoft)
                    .frame(width: 82, height: 82)
                Image(systemName: connection.type.systemImage)
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(hearth.ember)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(connection.name)
                    .font(.system(size: 28, weight: .semibold))
                    .lineLimit(1)
                Text(connection.type.displayName)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 360, height: 220, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(hearth.bgElevated)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(hearth.hairline, lineWidth: 2)
                }
        }
        .woodBacked(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .posterFocusRim(cornerRadius: 22)
    }
}

struct FolderBrowserView_tvOS: View {
    let route: FolderRoute_tvOS

    let onOpenFolder: (FolderRoute_tvOS) -> Void

    @State private var nodes: [RemoteNode] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var resolvingNodeID: String?
    @State private var playback: FilePlayback?
    @Environment(\.hearth) private var hearth

    struct FilePlayback: Identifiable {
        let id = UUID()
        let source: PlaybackSource
        let title: String
    }

    private var provider: FileBrowserProvider? {
        ProviderRegistry.shared.fileProvider(for: route.connection)
    }

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        Overline_tvOS(route.connection.name, color: hearth.ember)
                        Text(route.title)
                            .font(.hearthDisplay(56))
                            .lineLimit(1)
                    }

                    content
                }
                .padding(.horizontal, 80)
                .padding(.top, 118)
                .padding(.bottom, 90)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .fullScreenCover(item: $playback) { playback in
            FilePlayerView_tvOS(source: playback.source, title: playback.title) {
                self.playback = nil
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView()
                .scaleEffect(1.5)
                .frame(maxWidth: .infinity, minHeight: 400)
        } else if let errorText {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 50, weight: .semibold))
                    .foregroundStyle(.yellow)
                Text(errorText)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 860)
                Button("Retry") { Task { await load() } }
                    .buttonStyle(.envePrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 400)
            .focusSection()
        } else if nodes.isEmpty {
            Text("This folder is empty.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 400)
        } else {
            LazyVStack(spacing: 14) {
                ForEach(nodes) { node in
                    nodeRow(node)
                }
            }
            .frame(maxWidth: 1240)
        }
    }

    private func nodeRow(_ node: RemoteNode) -> some View {
        Button {
            if node.isDirectory {
                onOpenFolder(FolderRoute_tvOS(connection: route.connection, node: node))
            } else if node.isVideo {
                Task { await play(node) }
            }
        } label: {
            HStack(spacing: 22) {
                Image(systemName: node.isDirectory ? "folder.fill" : (node.isVideo ? "film" : "doc"))
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(node.isDirectory ? hearth.ember : (node.isVideo ? hearth.text : hearth.textTertiary))
                    .frame(width: 52)

                VStack(alignment: .leading, spacing: 6) {
                    Text(node.name)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let meta = nodeMeta(node) {
                        Text(meta)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if resolvingNodeID == node.id {
                    ProgressView()
                } else if node.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white.opacity(0.68))
                } else if node.isVideo {
                    Image(systemName: "play.circle")
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        }
        .buttonStyle(.tvRow)
        .disabled(!node.isDirectory && !node.isVideo)
        .opacity(!node.isDirectory && !node.isVideo ? 0.45 : 1)
    }

    private func nodeMeta(_ node: RemoteNode) -> String? {
        var parts: [String] = []
        if node.isDirectory {
            parts.append("Folder")
        } else if let size = node.size, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if let date = node.modifiedDate {
            parts.append(date.formatted(date: .abbreviated, time: .omitted))
        }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    private func load() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        guard let provider else {
            errorText = "This source is unavailable."
            return
        }
        do {
            let listed: [RemoteNode]
            if let node = route.node {
                listed = try await provider.listFolder(node)
            } else {
                listed = try await provider.listRoot()
            }
            nodes = listed.sorted {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func play(_ node: RemoteNode) async {
        guard let provider, resolvingNodeID == nil else { return }
        resolvingNodeID = node.id
        defer { resolvingNodeID = nil }
        do {
            let source = try await provider.resolvePlayable(node)
            playback = FilePlayback(source: source, title: node.name)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
