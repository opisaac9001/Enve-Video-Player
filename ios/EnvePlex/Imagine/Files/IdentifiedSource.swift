import SwiftUI

struct IdentifiedSource: Identifiable {
    let id = UUID()
    let source: PlaybackSource
    let title: String
}
