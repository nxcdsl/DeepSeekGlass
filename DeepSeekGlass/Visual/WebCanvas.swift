import SwiftUI
import WebKit

/// 保存 WKWebView 的弱引用，供导出等操作使用（不参与 SwiftUI 状态）。
final class WebViewBox {
    weak var webView: WKWebView?
}

/// 通用网页画布：HTML 片段与本地页面共用一套加载、缩放、报错逻辑。
struct WebCanvas: UIViewRepresentable {
    enum Source {
        case html(String)
        case file(URL, URL)

        var key: String {
            switch self {
            case .html(let html):
                return "html:\(html.count):\(html.hashValue)"
            case .file(let url, _):
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let stamp = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                return "file:\(url.path):\(stamp)"
            }
        }
    }

    var source: Source
    var scrollEnabled: Bool = true
    var box: WebViewBox = WebViewBox()
    var fitContent: Bool = false
    @Binding var isLoading: Bool
    @Binding var errorText: String?
    @Binding var jsErrors: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, errorText: $errorText, jsErrors: $jsErrors)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false

        let monitor = """
        (function () {
          function send(level, message) {
            try {
              window.webkit.messageHandlers.dslog.postMessage({ level: level, message: String(message).slice(0, 1200) });
            } catch (error) {}
          }
          window.addEventListener('error', function (event) {
            var text = event && event.message ? event.message : 'script error';
            send('error', text + ' @' + (event && event.lineno ? event.lineno : 0));
          });
          window.addEventListener('unhandledrejection', function (event) {
            var reason = event && event.reason;
            send('error', 'unhandled: ' + (reason && reason.message ? reason.message : reason));
          });
          var originalError = console.error;
          console.error = function () {
            send('error', Array.prototype.slice.call(arguments).join(' '));
            if (originalError) { originalError.apply(console, arguments); }
          };
        })();
        """
        configuration.userContentController.addUserScript(
            WKUserScript(source: monitor, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        configuration.userContentController.add(context.coordinator, name: "dslog")

        if fitContent {
            configuration.userContentController.addUserScript(
                WKUserScript(
                    source: "document.documentElement.classList.add('fit');",
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
        }

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bouncesZoom = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.isScrollEnabled = scrollEnabled
        webView.scrollView.minimumZoomScale = 0.2
        webView.scrollView.maximumZoomScale = 4
        box.webView = webView
        context.coordinator.load(source, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedKey != source.key {
            context.coordinator.load(source, in: webView)
        }
        webView.scrollView.isScrollEnabled = scrollEnabled
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "dslog")
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var loadedKey: String?
        private let isLoading: Binding<Bool>
        private let errorText: Binding<String?>
        private let jsErrors: Binding<Int>

        init(isLoading: Binding<Bool>, errorText: Binding<String?>, jsErrors: Binding<Int>) {
            self.isLoading = isLoading
            self.errorText = errorText
            self.jsErrors = jsErrors
        }

        func load(_ source: WebCanvas.Source, in webView: WKWebView) {
            loadedKey = source.key
            isLoading.wrappedValue = true
            errorText.wrappedValue = nil
            jsErrors.wrappedValue = 0
            switch source {
            case .html(let html):
                webView.loadHTMLString(html, baseURL: nil)
            case .file(let url, let access):
                webView.loadFileURL(url, allowingReadAccessTo: access)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading.wrappedValue = false
            errorText.wrappedValue = error.localizedDescription
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "dslog",
                  let body = message.body as? [String: Any],
                  let level = body["level"] as? String, level == "error" else { return }
            jsErrors.wrappedValue += 1
            if errorText.wrappedValue == nil, let text = body["message"] as? String {
                errorText.wrappedValue = text
            }
        }
    }
}
