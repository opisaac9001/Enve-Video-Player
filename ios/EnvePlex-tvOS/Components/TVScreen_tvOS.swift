import SwiftUI

// Tab screens inherit the shell background; pushed screens supply their own.
struct TVScreen<Accessory: View, Content: View>: View {
    let title: String
    var overline: String? = nil
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content

    @Environment(\.hearth) private var hearth
    @Environment(\.tvContentTopInset) private var topInset

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TVMetrics.sectionGap) {
                header
                content()
            }
            .padding(.horizontal, TVMetrics.screenH)
            .padding(.top, topInset)
            .padding(.bottom, TVMetrics.screenBottom)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The full-width region bridges controls that do not align with the tabs.
            .focusSection()
        }
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                if let overline {
                    Overline_tvOS(overline, color: hearth.ember)
                }
                Text(title)
                    .font(.tvScreenTitle)
                    .foregroundStyle(hearth.text)
            }
            Spacer(minLength: 16)
            accessory()
        }
    }
}

extension TVScreen where Accessory == EmptyView {
    init(
        title: String,
        overline: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.overline = overline
        self.accessory = { EmptyView() }
        self.content = content
    }
}

private struct TVContentTopInsetKey: EnvironmentKey {
    static let defaultValue = TVMetrics.screenTop
}

extension EnvironmentValues {
    var tvContentTopInset: CGFloat {
        get { self[TVContentTopInsetKey.self] }
        set { self[TVContentTopInsetKey.self] = newValue }
    }
}
