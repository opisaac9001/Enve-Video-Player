import UIKit

@MainActor
enum OrientationLock {
    static func lockLandscape() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        if UserDefaults.standard.bool(forKey: "enveplex.allowPortraitInPlayer") {
            request(.allButUpsideDown)
        } else {
            request(.landscape)
        }
    }

    static func unlock() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        request(.allButUpsideDown)
    }

    private static func request(_ orientations: UIInterfaceOrientationMask) {
        guard let scene = activeScene() else { return }
        // Update the root view controller's supported orientations first so the
        // subsequent geometry request is allowed to land.
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: orientations)
        scene.requestGeometryUpdate(prefs, errorHandler: handleGeometryRequestError)
    }

    private nonisolated static func handleGeometryRequestError(_: Error) {}

    private static func activeScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive }) ??
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
    }
}
