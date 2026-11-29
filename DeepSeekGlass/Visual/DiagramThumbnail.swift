import SwiftUI
import UIKit
import WebKit

/// 把图渲染成一张静态图片，供聊天列表里的预览卡使用。
/// 用图片代替常驻 WebView，滚动更跟手，也不会出现“滑到眼前才变白”的情况。
@MainActor
final class DiagramThumbnailStore {
    static let shared = DiagramThumbnailStore()

    private var cache: [String: UIImage] = [:]
    private var running: [String: Task<UIImage?, Never>] = [:]

    func image(for code: String, dark: Bool, width: CGFloat) async -> UIImage? {
        let key = "\(dark ? "d" : "l")-\(Int(width))-\(code.hashValue)"
        if let cached = cache[key] { return cached }
        if let task = running[key] { return await task.value }

        let task = Task { () -> UIImage? in
            await self.render(code: code, dark: dark, width: width)
        }
        running[key] = task
        let image = await task.value
        running[key] = nil

        if let image {
            if cache.count > 30 { cache.removeAll() }
            cache[key] = image
        }
        return image
    }

    private func render(code: String, dark: Bool, width: CGFloat) async -> UIImage? {
        guard let url = DiagramPage.prepare(code: code, dark: dark) else { return nil }
        let target = max(width, 120)

        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: target, height: 480))
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.configuration.userContentController.addUserScript(
            WKUserScript(
                source: "window.DS_FIT = true;",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )

        if let window = Self.hostWindow {
            webView.frame = CGRect(x: -target - 60, y: 0, width: target, height: 480)
            window.addSubview(webView)
        }

        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())

        var ready = false
        for _ in 0..<50 {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if let value = try? await webView.evaluateJavaScript("document.documentElement.classList.contains('done')"),
               (value as? Bool) == true {
                ready = true
                break
            }
        }

        guard ready else {
            webView.removeFromSuperview()
            return nil
        }

        try? await Task.sleep(nanoseconds: 160_000_000)

        let content = webView.scrollView.contentSize
        let height = min(max(content.height, 80), 5_000)
        webView.frame = CGRect(x: 0, y: 0, width: target, height: height)
        webView.layoutIfNeeded()

        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: 0, y: 0, width: target, height: height)
        let image: UIImage? = await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: configuration) { snapshot, _ in
                continuation.resume(returning: snapshot)
            }
        }

        webView.removeFromSuperview()
        return image
    }

    private static var hostWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }
}
