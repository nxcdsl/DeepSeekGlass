import Foundation

/// 把 Mermaid 源码编译成一个可离线打开的本地页面。
enum DiagramPage {
    static func prepare(code: String, dark: Bool) -> URL? {
        let manager = FileManager.default
        guard let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let root = caches.appendingPathComponent("Diagrams", isDirectory: true)
        let folder = root.appendingPathComponent(String(UInt(bitPattern: code.hashValue)), isDirectory: true)
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        let scriptURL = folder.appendingPathComponent("mermaid.min.js")
        let hasLocalScript = prepareScript(at: scriptURL, manager: manager)
        let html = makeHTML(code: code, dark: dark, hasLocalScript: hasLocalScript)
        let indexURL = folder.appendingPathComponent("index.html")
        do {
            try html.write(to: indexURL, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        return indexURL
    }

    private static func prepareScript(at url: URL, manager: FileManager) -> Bool {
        if manager.fileExists(atPath: url.path) { return true }
        guard let bundled = Bundle.main.url(forResource: "mermaid.min", withExtension: "js") else { return false }
        do {
            try manager.copyItem(at: bundled, to: url)
            return true
        } catch {
            return false
        }
    }

    private static func makeHTML(code: String, dark: Bool, hasLocalScript: Bool) -> String {
        let payload = jsonString(code)
        let theme = themeVariables(dark: dark)
        let background = dark ? "#000000" : "#FFFFFF"
        let script: String
        if hasLocalScript {
            script = "<script src=\"mermaid.min.js\"></script>"
        } else {
            script = "<script src=\"https://cdn.jsdelivr.net/npm/mermaid@10.9.5/dist/mermaid.min.js\"></script>"
        }
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=4.0, user-scalable=yes, viewport-fit=cover">
        <style>
          html, body { margin: 0; padding: 0; background: \(background); -webkit-text-size-adjust: 100%; }
          #stage { padding: 14px; display: flex; align-items: flex-start; justify-content: center; }
          #stage svg { max-width: 100%; height: auto; }
          .note { color: #8E8E93; font: 13px -apple-system, "PingFang SC", sans-serif; padding: 18px; text-align: center; width: 100%; }
        </style>
        </head>
        <body>
        <div id="stage"><div class="note">正在画图…</div></div>
        \(script)
        <script>
        (function () {
          var source = \(payload);
          function report(message) {
            try { window.webkit.messageHandlers.dslog.postMessage({ level: 'error', message: String(message) }); } catch (error) {}
          }
          function fail(message) {
            document.getElementById('stage').innerHTML = '<div class="note">图没有画出来：' + String(message) + '</div>';
            report(message);
          }
          function boot() {
            try {
              mermaid.initialize({
                startOnLoad: false,
                securityLevel: 'loose',
                theme: 'base',
                fontFamily: '-apple-system, "PingFang SC", "Helvetica Neue", sans-serif',
                themeVariables: \(theme)
              });
            } catch (error) {
              fail(error && error.message ? error.message : error);
              return;
            }
            mermaid.render('ds-diagram', source).then(function (result) {
              document.getElementById('stage').innerHTML = result.svg;
              var svg = document.querySelector('#stage svg');
              if (svg) {
                svg.removeAttribute('height');
                svg.style.maxWidth = '100%';
                svg.style.height = 'auto';
              }
            }).catch(function (error) {
              fail(error && error.message ? error.message : error);
            });
          }
          if (window.mermaid) { boot(); return; }
          var tries = 0;
          var timer = setInterval(function () {
            tries += 1;
            if (window.mermaid) { clearInterval(timer); boot(); }
            else if (tries > 120) { clearInterval(timer); fail('渲染组件未加载'); }
          }, 100);
        })();
        </script>
        </body>
        </html>
        """
    }

    private static func themeVariables(dark: Bool) -> String {
        if dark {
            return """
            {"background":"#000000","primaryColor":"#2C2C2E","primaryTextColor":"#F2F2F2","primaryBorderColor":"#48484A","secondaryColor":"#1C1C1E","tertiaryColor":"#111112","mainBkg":"#2C2C2E","nodeBorder":"#48484A","clusterBkg":"#1C1C1E","clusterBorder":"#3A3A3C","lineColor":"#8E8E93","textColor":"#F2F2F2","titleColor":"#F2F2F2","edgeLabelBackground":"#000000","labelBackground":"#000000","fontSize":"15px"}
            """
        }
        return """
        {"background":"#FFFFFF","primaryColor":"#F2F2F7","primaryTextColor":"#1C1C1E","primaryBorderColor":"#C7C7CC","secondaryColor":"#FFFFFF","tertiaryColor":"#F7F7FA","mainBkg":"#F2F2F7","nodeBorder":"#C7C7CC","clusterBkg":"#FFFFFF","clusterBorder":"#D1D1D6","lineColor":"#8E8E93","textColor":"#1C1C1E","titleColor":"#1C1C1E","edgeLabelBackground":"#FFFFFF","labelBackground":"#FFFFFF","fontSize":"15px"}
        """
    }

    private static func jsonString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
              let text = String(data: data, encoding: .utf8),
              text.hasPrefix("["), text.hasSuffix("]") else {
            return "\"\""
        }
        let inner = String(text.dropFirst().dropLast())
        return inner.replacingOccurrences(of: "</", with: "<\\/")
    }
}
