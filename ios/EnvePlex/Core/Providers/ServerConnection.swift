import Foundation

// A configured backend. Persisted to UserDefaults via Codable; secrets
// (token/password) are NOT encoded here — they live in the Keychain under
// `tokenKey`/`passwordKey` so a UserDefaults dump never leaks credentials.
//
// Explicit Codable so adding fields later won't fail decoding old data.
struct ServerConnection: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var url: String              // empty for .local; pre-filled for .torbox
    var type: ProviderType
    var username: String?
    var userId: String?          // Jellyfin/Emby user id
    var isConnected: Bool
    var lastVerified: Date?
    var selectedLibraryIds: Set<String>?
    var rootPath: String?        // file-browser root; Local bookmark id
    var customHeaders: [String: String]?
    var providerData: [String: String]?
    var mtlsEnabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        url: String,
        type: ProviderType,
        username: String? = nil,
        userId: String? = nil,
        isConnected: Bool = false,
        lastVerified: Date? = nil,
        selectedLibraryIds: Set<String>? = nil,
        rootPath: String? = nil,
        customHeaders: [String: String]? = nil,
        providerData: [String: String]? = nil,
        mtlsEnabled: Bool = false
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.type = type
        self.username = username
        self.userId = userId
        self.isConnected = isConnected
        self.lastVerified = lastVerified
        self.selectedLibraryIds = selectedLibraryIds
        self.rootPath = rootPath
        self.customHeaders = customHeaders
        self.providerData = providerData
        self.mtlsEnabled = mtlsEnabled
    }

    var tokenKey: String { "conn.\(id.uuidString).token" }
    var passwordKey: String { "conn.\(id.uuidString).password" }

    enum CodingKeys: String, CodingKey {
        case id, name, url, type, username, userId, isConnected
        case lastVerified, selectedLibraryIds, rootPath, customHeaders, providerData, mtlsEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        url = try c.decode(String.self, forKey: .url)
        type = try c.decode(ProviderType.self, forKey: .type)
        username = try c.decodeIfPresent(String.self, forKey: .username)
        userId = try c.decodeIfPresent(String.self, forKey: .userId)
        isConnected = try c.decodeIfPresent(Bool.self, forKey: .isConnected) ?? false
        lastVerified = try c.decodeIfPresent(Date.self, forKey: .lastVerified)
        selectedLibraryIds = try c.decodeIfPresent(Set<String>.self, forKey: .selectedLibraryIds)
        rootPath = try c.decodeIfPresent(String.self, forKey: .rootPath)
        customHeaders = try c.decodeIfPresent([String: String].self, forKey: .customHeaders)
        providerData = try c.decodeIfPresent([String: String].self, forKey: .providerData)
        mtlsEnabled = try c.decodeIfPresent(Bool.self, forKey: .mtlsEnabled) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(url, forKey: .url)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(username, forKey: .username)
        try c.encodeIfPresent(userId, forKey: .userId)
        try c.encode(isConnected, forKey: .isConnected)
        try c.encodeIfPresent(lastVerified, forKey: .lastVerified)
        try c.encodeIfPresent(selectedLibraryIds, forKey: .selectedLibraryIds)
        try c.encodeIfPresent(rootPath, forKey: .rootPath)
        try c.encodeIfPresent(customHeaders, forKey: .customHeaders)
        try c.encodeIfPresent(providerData, forKey: .providerData)
        try c.encode(mtlsEnabled, forKey: .mtlsEnabled)
    }
}
