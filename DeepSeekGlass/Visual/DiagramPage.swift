import Foundation

/// 把 Mermaid 源码编译成一个可离线打开的本地页面。
///
/// 页面由三部分组成：mermaid.min.js（渲染器）、diagram.js（预处理与容错）、
/// index.html（主题与画布）。三个文件都落在缓存目录，加载时无需联网。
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

        let hasLocalMermaid = copyResource(named: "mermaid.min", extension: "js", to: folder, manager: manager)
        _ = copyResource(named: "diagram", extension: "js", to: folder, manager: manager)

        let html = makeHTML(code: code, dark: dark, hasLocalMermaid: hasLocalMermaid)
        let indexURL = folder.appendingPathComponent("index.html")
        do {
            try html.write(to: indexURL, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        return indexURL
    }

    private static func copyResource(named name: String, extension ext: String, to folder: URL, manager: FileManager) -> Bool {
        let destination = folder.appendingPathComponent("\(name).\(ext)")
        if manager.fileExists(atPath: destination.path) { return true }
        guard let bundled = Bundle.main.url(forResource: name, withExtension: ext) else { return false }
        do {
            try manager.copyItem(at: bundled, to: destination)
            return true
        } catch {
            return false
        }
    }

    private static func makeHTML(code: String, dark: Bool, hasLocalMermaid: Bool) -> String {
        let payload = jsonString(code)
        let theme = themeVariables(dark: dark)
        let background = dark ? "#000000" : "#FFFFFF"
        let muted = dark ? "#8E8E93" : "#8A8A8E"
        let mermaidScript: String
        if hasLocalMermaid {
            mermaidScript = "<script src=\"mermaid.min.js\"></script>"
        } else {
            mermaidScript = "<script src=\"https://cdn.jsdelivr.net/npm/mermaid@10.9.5/dist/mermaid.min.js\"></script>"
        }
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=5.0, user-scalable=yes, viewport-fit=cover">
        <style>
          html, body { margin: 0; padding: 0; background: \(background); -webkit-text-size-adjust: 100%; }
          body { overflow-x: auto; }
          #stage { padding: 16px; display: block; box-sizing: border-box; min-width: 100%; }
          #stage svg { display: block; max-width: none; height: auto; }
          html.fit #stage { display: flex; justify-content: center; align-items: flex-start; padding: 12px; }
          html.fit #stage svg { max-width: 100%; }
          .note { color: \(muted); font: 15px -apple-system, "PingFang SC", sans-serif; padding: 22px; text-align: center; }
          .detail { color: \(muted); font: 12px -apple-system, "PingFang SC", sans-serif; padding: 0 18px 10px; text-align: center; opacity: .75; }
          .code { font: 11px ui-monospace, Menlo, monospace; color: \(muted); padding: 10px 16px 20px; white-space: pre-wrap; word-break: break-word; opacity: .55; }
        </style>
        </head>
        <body>
        <div id="stage"><div class="note">正在画图…</div></div>
        <script>window.DS_SOURCE = \(payload); window.DS_THEME = \(theme);</script>
        \(mermaidScript)
        <script src="diagram.js"></script>
        <script>
        setTimeout(function () {
          if (!window.DS_BOOTED) {
            document.body.innerHTML = '<div id="stage"><div class="note">渲染脚本没加载</div></div>';
          }
        }, 5000);
        </script>
        </body>
        </html>
        """
    }

    private static func themeVariables(dark: Bool) -> String {
        if dark {
            return """
            {"background":"#000000","primaryColor":"#2C2C2E","primaryTextColor":"#F2F2F2","primaryBorderColor":"#48484A","secondaryColor":"#1C1C1E","tertiaryColor":"#111112","mainBkg":"#2C2C2E","nodeBorder":"#48484A","clusterBkg":"#1C1C1E","clusterBorder":"#3A3A3C","lineColor":"#8E8E93","textColor":"#F2F2F2","titleColor":"#F2F2F2","edgeLabelBackground":"#000000","labelBackground":"#000000","fontSize":"16px"}
            """
        }
        return """
        {"background":"#FFFFFF","primaryColor":"#F2F2F7","primaryTextColor":"#1C1C1E","primaryBorderColor":"#C7C7CC","secondaryColor":"#FFFFFF","tertiaryColor":"#F7F7FA","mainBkg":"#F2F2F7","nodeBorder":"#C7C7CC","clusterBkg":"#FFFFFF","clusterBorder":"#D1D1D6","lineColor":"#8E8E93","textColor":"#1C1C1E","titleColor":"#1C1C1E","edgeLabelBackground":"#FFFFFF","labelBackground":"#FFFFFF","fontSize":"16px"}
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
