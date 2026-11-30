import WidgetKit
import SwiftUI

@main
struct EnvePlexWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ContinueWatchingWidget()
        #if canImport(ActivityKit)
        NowShowingLiveActivity()
        #endif
    }
}
