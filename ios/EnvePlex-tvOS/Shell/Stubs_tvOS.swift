import SwiftUI

struct PlaceholderScreen_tvOS: View {
    let title: String
    var body: some View {
        ZStack {
            DynamicBackground_tvOS()
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 62, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.hearthDisplay(56))
                    .multilineTextAlignment(.center)
                Text("This item type is not available in the Apple TV video app.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 760)
            }
            .padding(80)
        }
    }
}
