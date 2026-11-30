import Foundation

// Registers every provider factory once at launch. New providers are added here
// (and only here) — mirrors Enve's enveApp.bootstrapPlugins().
@MainActor
enum ProviderBootstrap {
    static func register() {
        let registry = ProviderRegistry.shared
        registry.register(media: { PlexMediaProvider(connection: $0) }, for: .plex)
        registry.register(media: { SiloMediaProvider(connection: $0) }, for: .silo)
        registry.register(media: { JellyfinMediaProvider(connection: $0) }, for: .jellyfin)
        registry.register(media: { EmbyMediaProvider(connection: $0) }, for: .emby)
        registry.register(media: { LocalMediaProvider(connection: $0) }, for: .local)
        registry.register(media: { FileMediaProvider(connection: $0) }, for: .webdav)
        registry.register(media: { FileMediaProvider(connection: $0) }, for: .torbox)
        registry.register(media: { FileMediaProvider(connection: $0) }, for: .premiumize)
        registry.register(file: { WebDAVFileProvider(connection: $0) }, for: .webdav)
        registry.register(file: { WebDAVFileProvider(connection: $0) }, for: .torbox)
        registry.register(file: { PremiumizeFileProvider(connection: $0) }, for: .premiumize)
    }
}
