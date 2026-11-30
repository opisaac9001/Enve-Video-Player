import AuthenticationServices
import UIKit

/// Anchors `ASWebAuthenticationSession` to the app's key window.
final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let anchor = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .keyWindow
        return anchor ?? ASPresentationAnchor()
    }
}
