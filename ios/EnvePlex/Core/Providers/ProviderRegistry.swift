import Foundation

// Creates and caches one provider instance per connection. Factories are
// registered once at launch by ProviderBootstrap (mirrors Enve's PluginRegistry).
@MainActor
final class ProviderRegistry {
    static let shared = ProviderRegistry()

    private var mediaFactories: [ProviderType: (ServerConnection) -> MediaProvider] = [:]
    private var fileFactories: [ProviderType: (ServerConnection) -> FileBrowserProvider] = [:]
    private var mediaCache: [UUID: MediaProvider] = [:]
    private var fileCache: [UUID: FileBrowserProvider] = [:]

    private init() {}

    func register(media factory: @escaping (ServerConnection) -> MediaProvider, for type: ProviderType) {
        mediaFactories[type] = factory
    }

    func register(file factory: @escaping (ServerConnection) -> FileBrowserProvider, for type: ProviderType) {
        fileFactories[type] = factory
    }

    func mediaProvider(for connection: ServerConnection) -> MediaProvider? {
        if let cached = mediaCache[connection.id] { return cached }
        guard let provider = mediaFactories[connection.type]?(connection) else { return nil }
        mediaCache[connection.id] = provider
        return provider
    }

    func mediaProvider(for connectionId: UUID) -> MediaProvider? {
        if let cached = mediaCache[connectionId] { return cached }
        guard let connection = ConnectionStore.shared.mediaSourceConnections
            .first(where: { $0.id == connectionId }) else { return nil }
        return mediaProvider(for: connection)
    }

    func fileProvider(for connection: ServerConnection) -> FileBrowserProvider? {
        if let cached = fileCache[connection.id] { return cached }
        guard let provider = fileFactories[connection.type]?(connection) else { return nil }
        fileCache[connection.id] = provider
        return provider
    }

    func invalidate(_ connectionId: UUID) {
        mediaCache[connectionId] = nil
        fileCache[connectionId] = nil
    }
}
