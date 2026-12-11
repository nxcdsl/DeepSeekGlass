import UIKit
import WebKit

/// 把画布内容导出成可分享的文件。
@MainActor
enum ExportService {
    static func pdfData(from webView: WKWebView) async -> Data? {
        await withCheckedContinuation { continuation in
            let configuration = WKPDFConfiguration()
            webView.createPDF(configuration: configuration) { result in
                switch result {
                case .success(let data):
                    continuation.resume(returning: data)
                case .failure:
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    static func image(from webView: WKWebView) async -> UIImage? {
        let content = webView.scrollView.contentSize
        guard content.width > 1, content.height > 1 else { return nil }

        let original = webView.frame
        let width = original.width > 1 ? original.width : content.width
        let height = min(content.height, 14000)
        webView.frame = CGRect(x: original.minX, y: original.minY, width: width, height: height)
        webView.layoutIfNeeded()

        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: 0, y: 0, width: width, height: height)

        let snapshot: UIImage? = await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: configuration) { image, _ in
                continuation.resume(returning: image)
            }
        }

        webView.frame = original
        webView.layoutIfNeeded()
        return snapshot
    }

    static func writeTemporary(_ data: Data, name: String, extension ext: String) -> URL? {
        let manager = FileManager.default
        guard let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        let url = caches.appendingPathComponent("\(name)-\(stamp).\(ext)")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
