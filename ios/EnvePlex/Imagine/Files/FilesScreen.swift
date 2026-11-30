import SwiftUI

/// Files — folder-style sources (WebDAV, TorBox, Premiumize). Same data flow
/// as the old FilesView: connections from ConnectionStore, browsed not merged.
struct FilesScreen: View {
    @State private var store = ConnectionStore.shared
    @State private var showAddSource = false

    @Environment(\.marquee) private var marquee
    @Environment(\.bottomBarInset) private var bottomBarInset

    var body: some View {
        NavigationStack {
            ZStack {
                marquee.bg.ignoresSafeArea()

                VStack(spacing: 0) {
                    header
                    if store.fileBrowserConnections.isEmpty {
                        emptyState
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        sourceList
                    }
                }
                .marqueeReadable()
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showAddSource) { AddSourceScreen() }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Files")
                .font(.marqueeScreenTitle)
                .foregroundStyle(marquee.text)
            Spacer()
            GlyphButton(systemImage: "plus", label: "Add Source") {
                showAddSource = true
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var sourceList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(store.fileBrowserConnections) { conn in
                    NavigationLink {
                        FolderBrowserScreen(connection: conn)
                    } label: {
                        sourceRow(conn)
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, 24)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, bottomBarInset + 16)
        }
    }

    private func sourceRow(_ conn: ServerConnection) -> some View {
        HStack(spacing: 14) {
            ProviderIcon(type: conn.type, size: 28)
                .frame(width: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(conn.name)
                    .font(.marqueeUI(16, weight: .medium))
                    .foregroundStyle(marquee.text)
                    .lineLimit(1)
                Text(conn.type.displayName)
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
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

    private var emptyState: some View {
        MarqueeEmpty(
            glyph: "folder",
            title: "No File Sources",
            line: "Add a WebDAV, TorBox, or Premiumize source to browse and play files.",
            actionTitle: "Add Source",
            action: { showAddSource = true }
        )
    }
}
