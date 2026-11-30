import SwiftUI
import UIKit

/// Re-enables the interactive pop gesture on pushed screens that hide the
/// system navigation bar (hiding the bar disables the edge swipe by default).
private struct MarqueeSwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SwipeBackController {
        SwipeBackController()
    }

    func updateUIViewController(_ uiViewController: SwipeBackController, context: Context) {}

    final class SwipeBackController: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let gesture = navigationController?.interactivePopGestureRecognizer else { return }
            gesture.delegate = nil
            gesture.isEnabled = true
        }
    }
}

extension View {
    func marqueeSwipeBack() -> some View {
        background(MarqueeSwipeBack().frame(width: 0, height: 0))
    }
}
