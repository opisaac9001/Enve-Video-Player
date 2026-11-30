import Foundation
import UIKit

enum EmbyConnectError: Error {
    case invalidURL
    case signInFailed
}

// Emby Connect is an unofficial cloud API; callers must retain manual server sign-in.
final class EmbyConnectService {
    struct ConnectAuth {
        let connectUserId: String
        let token: String
    }

    struct ConnectServer: Identifiable {
        let systemId: String
        let name: String
        let accessKey: String
        let url: String?
        let localAddress: String?

        var id: String { systemId }
    }

    struct ExchangeResult {
        let serverUrl: String
        let accessToken: String
        let localUserId: String
    }

    private let appHeader = "Enve Video Player/1.0"
    private let clientName = "Enve Video Player"
    private let clientVersion = "1.0"
    private let session = URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 20)
    private let decoder = JSONDecoder()

    private struct AuthResponse: Decodable {
        struct AuthUser: Decodable { let Id: String? }
        let AccessToken: String?
        let ConnectUserId: String?
        let User: AuthUser?
    }

    private struct ServerEntry: Decodable {
        let SystemId: String?
        let Name: String?
        let AccessKey: String?
        let Url: String?
        let LocalAddress: String?
    }

    private struct ExchangeResponse: Decodable {
        let AccessToken: String?
        let LocalUserId: String?
    }

    func authenticate(nameOrEmail: String, password: String) async throws -> ConnectAuth {
        guard let url = URL(string: "https://connect.emby.media/service/user/authenticate") else {
            throw EmbyConnectError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(appHeader, forHTTPHeaderField: "X-Application")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formBody([("nameOrEmail", nameOrEmail), ("rawpw", password)])
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw EmbyConnectError.signInFailed
        }
        let result = try? decoder.decode(AuthResponse.self, from: data)
        guard let token = result?.AccessToken,
              let userId = result?.ConnectUserId ?? result?.User?.Id else {
            throw EmbyConnectError.signInFailed
        }
        return ConnectAuth(connectUserId: userId, token: token)
    }

    func servers(auth: ConnectAuth) async -> [ConnectServer] {
        var comps = URLComponents(string: "https://connect.emby.media/service/servers")
        comps?.queryItems = [.init(name: "userId", value: auth.connectUserId)]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue(appHeader, forHTTPHeaderField: "X-Application")
        req.setValue(auth.token, forHTTPHeaderField: "X-Connect-UserToken")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let entries = try? decoder.decode([ServerEntry].self, from: data)
        else { return [] }
        return entries.compactMap { entry in
            guard let key = entry.AccessKey else { return nil }
            return ConnectServer(
                systemId: entry.SystemId ?? key,
                name: entry.Name ?? "Emby Server",
                accessKey: key,
                url: entry.Url,
                localAddress: entry.LocalAddress
            )
        }
    }

    /// Exchanges the per-server AccessKey for a local session token. Tries the LAN
    /// address first, then the remote URL, returning the first that answers.
    func exchange(server: ConnectServer, connectUserId: String, deviceId: String) async -> ExchangeResult? {
        var candidates: [String] = []
        for raw in [server.localAddress, server.url].compactMap({ $0 }) {
            var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while base.hasSuffix("/") { base.removeLast() }
            if !base.isEmpty, !candidates.contains(base) { candidates.append(base) }
        }
        for base in candidates {
            if let result = try? await exchangeAt(base: base, accessKey: server.accessKey,
                                                  connectUserId: connectUserId, deviceId: deviceId) {
                return result
            }
        }
        return nil
    }

    private func exchangeAt(base: String, accessKey: String, connectUserId: String, deviceId: String) async throws -> ExchangeResult {
        var comps = URLComponents(string: base + "/emby/Connect/Exchange")
        comps?.queryItems = [
            .init(name: "format", value: "json"),
            .init(name: "ConnectUserId", value: connectUserId)
        ]
        guard let url = comps?.url else { throw EmbyConnectError.invalidURL }
        let authHeader = "Emby Client=\"\(clientName)\", Device=\"\(UIDevice.current.name)\", DeviceId=\"\(deviceId)\", Version=\"\(clientVersion)\""
        var req = URLRequest(url: url)
        req.setValue(accessKey, forHTTPHeaderField: "X-Emby-Token")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        req.setValue(authHeader, forHTTPHeaderField: "X-Emby-Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw EmbyConnectError.signInFailed
        }
        let result = try decoder.decode(ExchangeResponse.self, from: data)
        guard let token = result.AccessToken, let localUserId = result.LocalUserId else {
            throw EmbyConnectError.signInFailed
        }
        return ExchangeResult(serverUrl: base, accessToken: token, localUserId: localUserId)
    }

    private func formBody(_ fields: [(String, String)]) -> Data {
        var comps = URLComponents()
        comps.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLQueryItem leaves "+" literal, which form decoding reads as a space.
        let encoded = (comps.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        return Data(encoded.utf8)
    }
}
