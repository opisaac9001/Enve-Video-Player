import SwiftUI

// Keys include the connection ID because library IDs are only unique within a server.
@MainActor
@Observable
final class LibraryVisibilityStore {
    static let shared = LibraryVisibilityStore()

    private let defaultsKey = "enveplex.hiddenLibraries.v1"
    private(set) var hidden: Set<String>

    private init() {
        hidden = Set(UserDefaults.standard.stringArray(forKey: defaultsKey) ?? [])
    }

    // Entries are stored under the provider-scoped library id ("<uuid>:<key>",
    // what fetchLibraries returns). Items carry the raw section key, so a raw
    // query also checks its scoped form.
    func isHidden(connectionID: UUID, libraryID: String) -> Bool {
        hidden.contains(entry(connectionID, libraryID))
            || hidden.contains(entry(connectionID, "\(connectionID.uuidString):\(libraryID)"))
    }

    func setHidden(_ isHidden: Bool, connectionID: UUID, libraryID: String) {
        if isHidden {
            hidden.insert(entry(connectionID, libraryID))
        } else {
            hidden.remove(entry(connectionID, libraryID))
        }
        UserDefaults.standard.set(Array(hidden).sorted(), forKey: defaultsKey)
        // Rides the existing refresh wiring so Home/Libraries/Search reload.
        NotificationCenter.default.post(name: .connectionsChanged, object: nil)
    }

    private func entry(_ connectionID: UUID, _ libraryID: String) -> String {
        "\(connectionID.uuidString)|\(libraryID)"
    }
}
