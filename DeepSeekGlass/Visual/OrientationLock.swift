import UIKit

/// 全屏查看时才允许横屏；其余页面保持竖屏。
@MainActor
final class OrientationLock {
    static let shared = OrientationLock()

    private(set) var landscapeAllowed = false

    func setLandscapeAllowed(_ allowed: Bool) {
        guard landscapeAllowed != allowed else { return }
        landscapeAllowed = allowed
        apply(mask: allowed ? .allButUpsideDown : .portrait)
    }

    func toggle() {
        guard landscapeAllowed else { return }
        let current = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .interfaceOrientation
        let isPortrait = current == .portrait || current == .portraitUpsideDown
        apply(mask: isPortrait ? .landscapeRight : .portrait)
    }

    private func apply(mask: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.shared.landscapeAllowed ? .allButUpsideDown : .portrait
    }
}
