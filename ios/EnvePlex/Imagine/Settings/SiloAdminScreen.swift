import SwiftUI

// Require an admin role and a successful protected request before exposing controls.
struct SiloAdminScreen: View {
    @State private var store = ConnectionStore.shared
    @State private var selectedConnectionID: UUID?
    @State private var accessState: AdminAccessState = .checking
    @State private var adminUser: SiloAccount?
    @State private var stats: SiloAdminStats?
    @State private var status: SiloServerStatus?
    @State private var libraries: [SiloLibrary] = []
    @State private var sessions: [SiloPlaybackSession] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showRestartConfirmation = false

    @Environment(\.marquee) private var marquee

    private enum AdminAccessState: Equatable {
        case checking
        case granted
        case denied(username: String, role: String)
        case failed(String)
    }

    private var siloConnections: [ServerConnection] {
        store.libraryStyleConnections.filter { $0.type == .silo }
    }

    private var selectedConnection: ServerConnection? {
        if let selectedConnectionID,
           let connection = siloConnections.first(where: { $0.id == selectedConnectionID }) {
            return connection
        }
        return siloConnections.first
    }

    private var provider: SiloMediaProvider? {
        guard let selectedConnection else { return nil }
        return ProviderRegistry.shared.mediaProvider(for: selectedConnection) as? SiloMediaProvider
    }

    var body: some View {
        MarqueeSettingsLayout(title: "Silo") {
            MarqueeSettingsHero(
                title: "Silo Admin",
                subtitle: "Server controls are available only after Enve confirms this Silo account is a server admin.",
                badge: accessBadge
            )

            if siloConnections.isEmpty {
                emptyState
            } else {
                connectionPicker
                switch accessState {
                case .checking:
                    verifyingState
                case .denied(let username, let role):
                    lockedState(username: username, role: role)
                case .failed(let message):
                    failedState(message)
                case .granted:
                    adminSummaryCard
                    if let errorMessage { MarqueeConnectErrorBanner(message: errorMessage) }
                    statusCard
                    statsCard
                    sessionsCard
                    librariesCard
                    actionsCard
                }
            }
        }
        .task { await verifyAccessAndLoad() }
        .refreshable { await verifyAccessAndLoad() }
        .onChange(of: selectedConnectionID) { _, _ in
            clearDashboardData()
            Task { await verifyAccessAndLoad() }
        }
        .confirmationDialog("Restart Silo", isPresented: $showRestartConfirmation, titleVisibility: .visible) {
            Button("Restart Server", role: .destructive) {
                runAction { try await $0.restartServer() }
            }
        } message: {
            Text("This asks the Silo server to restart.")
        }
    }

    private var accessBadge: String? {
        switch accessState {
        case .checking: return "Checking Access"
        case .granted: return "Admin Confirmed"
        case .denied: return "Locked"
        case .failed: return "Needs Attention"
        }
    }

    private var emptyState: some View {
        MarqueeSettingsCard {
            VStack(spacing: 12) {
                Image("SiloLogo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 48, height: 48)
                    .opacity(0.7)
                Text("No Silo Server Connected")
                    .font(.marqueeUI(15, weight: .semibold))
                    .foregroundStyle(marquee.text)
                Text("Add a Silo source first, then return here for admin controls.")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
    }

    private var connectionPicker: some View {
        MarqueeSettingsCard {
            HStack(spacing: 12) {
                Image("SiloLogo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Server")
                        .font(.marqueeUI(15, weight: .medium))
                        .foregroundStyle(marquee.text)
                    Text(selectedConnection?.url ?? "")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                if siloConnections.count > 1 {
                    Picker("", selection: Binding(
                        get: { selectedConnection?.id },
                        set: { selectedConnectionID = $0 }
                    )) {
                        ForEach(siloConnections) { connection in
                            Text(connection.name).tag(Optional(connection.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(marquee.ember)
                }
                Button {
                    Task { await verifyAccessAndLoad() }
                } label: {
                    Image(systemName: isLoading || accessState == .checking ? "hourglass" : "arrow.clockwise")
                        .foregroundStyle(marquee.ember)
                }
                .buttonStyle(.borderless)
                .disabled(isLoading || accessState == .checking)
                .accessibilityLabel("Refresh dashboard")
            }
        }
    }

    private var verifyingState: some View {
        MarqueeSettingsCard {
            HStack(spacing: 14) {
                ProgressView().tint(marquee.ember)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Confirming Admin Access")
                        .font(.marqueeUI(15, weight: .semibold))
                        .foregroundStyle(marquee.text)
                    Text("Enve is checking the Silo account role and probing a protected admin endpoint.")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func lockedState(username: String, role: String) -> some View {
        MarqueeSettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    MarqueeIconCircle(systemName: "lock.shield.fill", tint: marquee.statusWarn, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Admin Access Required")
                            .font(.marqueeUI(15, weight: .semibold))
                            .foregroundStyle(marquee.text)
                        Text("Signed in as \(username)")
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }

                Text("This Silo account reports the role \"\(role.isEmpty ? "user" : role)\". Enve only shows server controls after Silo confirms the account has the admin role.")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    Task { await verifyAccessAndLoad() }
                } label: {
                    Label("Check Again", systemImage: "arrow.clockwise")
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func failedState(_ message: String) -> some View {
        MarqueeSettingsCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.marqueeUI(18))
                        .foregroundStyle(marquee.statusWarn)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Could Not Confirm Access")
                            .font(.marqueeUI(15, weight: .semibold))
                            .foregroundStyle(marquee.text)
                        Text(message)
                            .font(.marqueeUI(12))
                            .foregroundStyle(marquee.textSecondary)
                    }
                }

                Button {
                    Task { await verifyAccessAndLoad() }
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.marqueeUI(14, weight: .semibold))
                        .foregroundStyle(marquee.ember)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private var adminSummaryCard: some View {
        MarqueeSettingsCard {
            HStack(spacing: 12) {
                MarqueeIconCircle(systemName: "checkmark.shield.fill", tint: marquee.statusOK, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Server Admin Confirmed")
                        .font(.marqueeUI(15, weight: .semibold))
                        .foregroundStyle(marquee.text)
                    Text(adminUser.map { "\($0.username) • \($0.role)" } ?? "Protected admin API accepted this session")
                        .font(.marqueeUI(12))
                        .foregroundStyle(marquee.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var statusCard: some View {
        MarqueeSettingsCard {
            MarqueeSettingsSection(title: "Server Status")
            if let status {
                metricRow("Started", value: status.startedAt.formatted(date: .abbreviated, time: .shortened), icon: "power")
                MarqueeDivider()
                metricRow("Restart Required", value: status.restartRequired ? (status.restartRequiredReason ?? "Yes") : "No", icon: "arrow.triangle.2.circlepath")
                MarqueeDivider()
                metricRow("Restart Requested", value: status.restartRequested ? "Yes" : "No", icon: "restart")
            } else {
                loadingRow
            }
        }
    }

    private var statsCard: some View {
        MarqueeSettingsCard {
            MarqueeSettingsSection(title: "Catalog")
            if let stats {
                metricRow("Items", value: "\(stats.totalItems)", icon: "rectangle.stack")
                MarqueeDivider()
                metricRow("Movies", value: "\(stats.totalMovies)", icon: "film")
                MarqueeDivider()
                metricRow("Shows", value: "\(stats.totalShows)", icon: "tv")
                MarqueeDivider()
                metricRow("Files", value: "\(stats.totalFiles)", icon: "externaldrive")
                MarqueeDivider()
                metricRow("Storage", value: ByteCountFormatter.string(fromByteCount: stats.totalStorageBytes, countStyle: .file), icon: "internaldrive")
                MarqueeDivider()
                metricRow("Users", value: "\(stats.totalUsers)", icon: "person.2")
            } else {
                loadingRow
            }
        }
    }

    private var sessionsCard: some View {
        MarqueeSettingsCard {
            MarqueeSettingsSection(title: "Active Sessions")
            if sessions.isEmpty {
                Text("No active streams")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                    sessionRow(session)
                    if index < sessions.count - 1 { MarqueeDivider() }
                }
            }
        }
    }

    private var librariesCard: some View {
        MarqueeSettingsCard {
            MarqueeSettingsSection(title: "Libraries")
            if libraries.isEmpty {
                Text("No libraries returned")
                    .font(.marqueeUI(14))
                    .foregroundStyle(marquee.textSecondary)
            } else {
                ForEach(Array(libraries.enumerated()), id: \.element.id) { index, library in
                    libraryRow(library)
                    if index < libraries.count - 1 { MarqueeDivider() }
                }
            }
        }
    }

    private var actionsCard: some View {
        MarqueeSettingsCard {
            MarqueeSettingsSection(title: "Actions")
            MarqueeSettingsActionRow(
                title: "Scan Libraries",
                subtitle: "Ask Silo to scan all configured libraries",
                icon: "waveform.path.ecg"
            ) {
                runAction { try await $0.refreshAllLibraries() }
            }
            MarqueeDivider()
            MarqueeSettingsActionRow(
                title: "Cancel Scan",
                subtitle: "Cancel the current Silo scan job",
                icon: "xmark.circle.fill"
            ) {
                runAction { try await $0.cancelScan() }
            }
            MarqueeDivider()
            MarqueeSettingsActionRow(
                title: "Restart Server",
                subtitle: "Request a Silo server restart",
                icon: "restart.circle.fill",
                role: .destructive
            ) {
                showRestartConfirmation = true
            }
        }
    }

    private var loadingRow: some View {
        HStack(spacing: 10) {
            ProgressView().tint(marquee.ember)
            Text("Loading...")
                .font(.marqueeUI(14))
                .foregroundStyle(marquee.textSecondary)
            Spacer()
        }
    }

    private func metricRow(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.marqueeUI(15, weight: .medium))
                .foregroundStyle(marquee.ember)
                .frame(width: 28)
            Text(title)
                .font(.marqueeUI(14, weight: .medium))
                .foregroundStyle(marquee.text)
            Spacer()
            Text(value)
                .font(.marqueeUI(14))
                .foregroundStyle(marquee.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 4)
    }

    private func sessionRow(_ session: SiloPlaybackSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(session.mediaTitle)
                    .font(.marqueeUI(14, weight: .semibold))
                    .foregroundStyle(marquee.text)
                    .lineLimit(1)
                Spacer()
                Text(session.isPaused ? "Paused" : "Playing")
                    .font(.marqueeUI(12, weight: .medium))
                    .foregroundStyle(session.isPaused ? marquee.textSecondary : marquee.statusOK)
            }
            Text([session.username, session.profileName, session.clientName].compactMap { $0 }.joined(separator: " • "))
                .font(.marqueeUI(12))
                .foregroundStyle(marquee.textSecondary)
                .lineLimit(1)
            Text("\(formatSeconds(session.positionSeconds)) • \(session.playMethod)")
                .font(.marqueeUI(11))
                .foregroundStyle(marquee.textTertiary)
        }
        .padding(.vertical, 4)
    }

    private func libraryRow(_ library: SiloLibrary) -> some View {
        HStack(spacing: 12) {
            Image(systemName: library.type.siloAdminLibraryIcon)
                .foregroundStyle(marquee.ember)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(library.name)
                    .font(.marqueeUI(14, weight: .medium))
                    .foregroundStyle(marquee.text)
                Text(library.type)
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.textSecondary)
            }
            Spacer()
            if library.enabled == false {
                Text("Disabled")
                    .font(.marqueeUI(12))
                    .foregroundStyle(marquee.statusWarn)
            }
        }
        .padding(.vertical, 4)
    }

    private func verifyAccessAndLoad() async {
        guard let provider else { return }
        accessState = .checking
        errorMessage = nil
        clearDashboardData(keepAccess: true)

        do {
            let user = try await provider.fetchCurrentUser()
            adminUser = user
            let role = user.role.trimmingCharacters(in: .whitespacesAndNewlines)
            guard role.lowercased() == "admin" else {
                accessState = .denied(username: user.username, role: role.isEmpty ? "user" : role)
                return
            }

            status = try await provider.fetchServerStatus()
            accessState = .granted
            await loadDashboardData()
        } catch {
            adminUser = nil
            accessState = .failed(error.localizedDescription)
        }
    }

    private func loadDashboardData() async {
        guard let provider else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let statsTask = try? provider.fetchAdminStats()
        async let librariesTask = try? provider.fetchAdminLibraries()
        async let sessionsTask = try? provider.fetchAdminSessions()

        stats = await statsTask
        libraries = await librariesTask ?? []
        sessions = await sessionsTask ?? []

        if stats == nil {
            errorMessage = "Admin access was confirmed, but Enve could not load all dashboard data."
        }
    }

    private func runAction(_ action: @escaping @MainActor (SiloMediaProvider) async throws -> Void) {
        guard let provider else { return }
        Task {
            do {
                try await action(provider)
                await verifyAccessAndLoad()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func clearDashboardData(keepAccess: Bool = false) {
        stats = nil
        status = nil
        libraries = []
        sessions = []
        errorMessage = nil
        if !keepAccess {
            adminUser = nil
            accessState = .checking
        }
    }

    private func formatSeconds(_ value: Double) -> String {
        let seconds = Int(value)
        return String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }
}

private extension String {
    var siloAdminLibraryIcon: String {
        let value = lowercased()
        if value.contains("movie") { return "film" }
        if value.contains("series") || value.contains("show") || value.contains("tv") { return "tv" }
        if value.contains("audio") { return "headphones" }
        if value.contains("book") { return "book" }
        return "folder"
    }
}
