import SwiftUI

struct QuickConnectView_tvOS: View {
    let backend: TVBackend
    let serverURL: String
    var name: String? = nil
    var replacing: ServerConnection? = nil
    let onConnected: () -> Void

    @Environment(\.dismiss) private var dismiss

    enum Phase {
        case requesting
        case awaiting(code: String)
        case error(String)
    }

    @State private var phase: Phase = .requesting
    @State private var pollTask: Task<Void, Never>?
    @State private var isVisible = false

    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            VStack(spacing: 34) {
                header

                switch phase {
                case .requesting:
                    VStack(spacing: 18) {
                        ProgressView()
                            .scaleEffect(1.5)
                        Text("Generating code…")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 900, maxHeight: .infinity)
                case .awaiting(let code):
                    awaitingBody(code: code)
                case .error(let message):
                    errorBody(message)
                }
            }
            .frame(maxWidth: 980)
            .padding(.horizontal, 70)
            .padding(.vertical, 60)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            isVisible = true
            await start()
        }
        .onDisappear {
            isVisible = false
            pollTask?.cancel()
            pollTask = nil
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Quick Connect")
                    .font(.hearthDisplay(54))
                Text("Approve this connection in your \(backend.displayName) app or web client.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .buttonStyle(.enveSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func awaitingBody(code: String) -> some View {
        HStack(spacing: 34) {
            VStack(alignment: .leading, spacing: 26) {
                Label("Open Quick Connect in \(backend.displayName)", systemImage: "1.circle.fill")
                Label("Enter the code below", systemImage: "2.circle.fill")
                Label("Return here once it is approved", systemImage: "3.circle.fill")
            }
            .font(.title3)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 22) {
                Image(systemName: "qrcode")
                    .font(.system(size: 72))
                    .foregroundStyle(.white, tintColor)

                Text(code)
                    .font(.system(size: 76, weight: .bold, design: .monospaced))
                    .tracking(8)
                    .foregroundStyle(tintColor)

                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for approval…")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 420)
            .padding(.horizontal, 28)
            .padding(.vertical, 36)
            .enveGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(.white.opacity(0.06), lineWidth: 1)
            }
        }
    }

    private func errorBody(_ message: String) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.orange)
            Text(message)
                .font(.title3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 760)
            HStack(spacing: 18) {
                Button("Try again") { Task { await start() } }
                    .buttonStyle(.envePrimary)
                Button("Back") { dismiss() }
                    .buttonStyle(.enveSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tintColor: Color {
        switch backend.providerType {
        case .jellyfin: return Color(red: 0.47, green: 0.36, blue: 0.78)
        case .emby: return Color(red: 0.32, green: 0.71, blue: 0.36)
        default: return ThemeManager.shared.themeColor
        }
    }

    @MainActor
    private func start() async {
        pollTask?.cancel()
        phase = .requesting
        do {
            let result = try await SourceConnector.startJellyfinQuickConnect(
                type: backend.providerType, serverURL: serverURL, name: name, replacing: replacing
            )
            guard isVisible else { return }
            phase = .awaiting(code: result.code)
            let provider = result.provider
            let secret = result.secret
            let replacing = replacing
            pollTask = Task {
                let err = await SourceConnector.pollJellyfinQuickConnect(
                    provider: provider, secret: secret, replacing: replacing,
                    onConnected: { onConnected() }
                )
                guard !Task.isCancelled else { return }
                if let err { phase = .error(err) }
            }
        } catch {
            guard isVisible else { return }
            phase = .error(error.localizedDescription)
        }
    }
}
