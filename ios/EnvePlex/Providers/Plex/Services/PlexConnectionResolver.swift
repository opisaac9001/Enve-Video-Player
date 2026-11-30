import Foundation
import Network
import Combine

// Race advertised Plex endpoints again when the network changes or requests fail.
@MainActor
final class PlexConnectionResolver: ObservableObject {
    static let shared = PlexConnectionResolver()

    @Published private(set) var currentURL: String?

    private var server: PlexServer?
    private var token: String = ""

    // In-flight race; only one resolution at a time.
    private var resolveTask: Task<String?, Never>?

    private let pathMonitor = NWPathMonitor()
    private let pathQueue = DispatchQueue(label: "com.enveplex.path-monitor")
    private var currentPathIsExpensive = false        // cellular / personal hotspot
    private var currentPathHasWiFi = false
    // True once NWPathMonitor has delivered its first update. Until then we don't
    // filter LAN candidates — defaulting to "try everything" matches the pre-resolver
    // behavior so home-network users aren't blocked during the brief startup window.
    private var pathDetermined = false

    private let fastProbeSession: URLSession
    private let slowProbeSession: URLSession

    private init() {
        fastProbeSession = Self.makeProbeSession(timeout: 1)
        slowProbeSession = Self.makeProbeSession(timeout: 8)
        currentURL = PlexAuthStore.shared.loadServerUrl()
        startPathMonitor()
    }

    private static func makeProbeSession(timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config, delegate: InsecureSessionDelegate(), delegateQueue: nil)
    }

    // MARK: - Configuration

    func setActiveServer(_ server: PlexServer, token: String) {
        self.server = server
        self.token = token
        // Hydrate from persisted hint so artwork URLs work before the first race finishes.
        if currentURL == nil, !server.uri.isEmpty {
            currentURL = server.uri
        }
    }

    func clear() {
        server = nil
        token = ""
        currentURL = nil
        resolveTask?.cancel()
        resolveTask = nil
    }

    // MARK: - Resolution

    // Returns a known-good base URL. The cached URL is trusted until a request actually
    // fails (PlexVideoService calls markCurrentStale) or until NWPathMonitor reports the
    // network changed. Re-testing every call would add a 3s probe to every request.
    func currentServerURL() async throws -> String {
        if let url = currentURL, !url.isEmpty { return url }
        if let url = await resolveOnce() { return url }
        throw PlexError.serverUnreachable
    }

    // Called by the video service on a connection-class failure so the next request
    // forces a fresh race instead of retrying the same dead URL.
    func markCurrentStale() {
        currentURL = nil
    }

    func recordResolvedURL(_ url: String) {
        currentURL = url
        PlexAuthStore.shared.saveServerUrl(url)
    }

    // MARK: - Internal

    private func resolveOnce() async -> String? {
        if let inflight = resolveTask {
            return await inflight.value
        }
        let task = Task { [weak self] () -> String? in
            guard let self else { return nil }
            return await self.race()
        }
        resolveTask = task
        let result = await task.value
        resolveTask = nil
        if let result {
            currentURL = result
            PlexAuthStore.shared.saveServerUrl(result)
        }
        return result
    }

    private func race() async -> String? {
        guard let server, !token.isEmpty else { return nil }

        // Order by preference, then filter by reachability for the current network path.
        let sorted = server.sortedConnections
        let candidates = sorted.filter { !$0.isRelay && isReachableOnCurrentPath($0) }
            + sorted.filter(\.isRelay)
        if let resolved = await raceConnections(candidates, session: fastProbeSession) {
            return resolved
        }
        return await raceConnections(candidates, session: slowProbeSession)
    }

    private func raceConnections(_ candidates: [PlexConnection], session: URLSession) async -> String? {
        guard !candidates.isEmpty else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            for conn in candidates {
                group.addTask { [self] in
                    await testConnection(uri: conn.uri, session: session) ? conn.uri : nil
                }
            }
            for await result in group {
                if let result { group.cancelAll(); return result }
            }
            return nil
        }
    }

    private func testConnection(uri: String, session: URLSession) async -> Bool {
        guard let url = URL(string: "\(uri)/identity") else { return false }
        var req = URLRequest(url: url)
        req.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        do {
            let (_, response) = try await session.data(for: req)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch { return false }
    }

    private func cachedURLIsLanOnly() -> Bool {
        guard let url = currentURL, let host = URL(string: url)?.host else { return false }
        return NetworkHostUtils.isLocalNetworkHost(host)
    }

    // Skip LAN-only candidates when we *know* the phone is off-WiFi. Until the path
    // monitor has reported at least once, we don't filter — the cost of testing a LAN
    // host that can't be reached is one extra 3s timeout, but the cost of filtering
    // before we know the path is locking out home-WiFi users entirely.
    private func isReachableOnCurrentPath(_ conn: PlexConnection) -> Bool {
        guard pathDetermined else { return true }
        let host = URL(string: conn.uri)?.host ?? conn.address ?? ""
        let isLanHost = NetworkHostUtils.isLocalNetworkHost(host)
        if isLanHost && !currentPathHasWiFi { return false }
        return true
    }

    // MARK: - Path monitoring

    private func startPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.handlePathUpdate(path)
            }
        }
        pathMonitor.start(queue: pathQueue)
    }

    private func handlePathUpdate(_ path: NWPath) {
        let wasDetermined = pathDetermined
        let hadWiFi = currentPathHasWiFi
        let wasExpensive = currentPathIsExpensive

        // On the iOS Simulator the active interface is reported as .other rather than
        // .wifi/.wiredEthernet; treat "satisfied + not expensive + not cellular" as
        // a LAN-capable path so dev builds aren't accidentally locked out of LAN hosts.
        let isOnRealWiFi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
        let isOnCellular = path.usesInterfaceType(.cellular)
        let looksLikeLAN = path.status == .satisfied && !path.isExpensive && !isOnCellular
        currentPathHasWiFi = isOnRealWiFi || looksLikeLAN
        currentPathIsExpensive = path.isExpensive
        pathDetermined = true

        // Invalidate on a real network transition. Also invalidate on the *first* path
        // update if we're off-WiFi and the persisted URL points at a LAN host — that
        // URL was saved during a previous WiFi session and is unreachable on cellular.
        // Without this, cold-start on cellular trusts the stale LAN URL and every
        // request burns a full timeout before the fetch-level retry kicks in.
        let pathTransitioned = wasDetermined && (hadWiFi != currentPathHasWiFi || wasExpensive != currentPathIsExpensive)
        let firstUpdateOffWiFiWithLanCache = !wasDetermined && !currentPathHasWiFi && cachedURLIsLanOnly()
        if pathTransitioned || firstUpdateOffWiFiWithLanCache {
            currentURL = nil
            resolveTask?.cancel()
            resolveTask = nil
        }
    }
}
