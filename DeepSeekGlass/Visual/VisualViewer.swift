import SwiftUI
import UIKit

/// 全屏查看器：网页与图表共用，横屏、缩放、刷新、导出都在这里。
struct VisualViewer: View {
    enum Kind {
        case html(String)
        case diagram(String)
    }

    let kind: Kind

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var box = WebViewBox()
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var jsErrors = 0
    @State private var pageURL: URL?
    @State private var shareURL: URL?
    @State private var isExporting = false
    @State private var note: String?

    var body: some View {
        ZStack(alignment: .top) {
            backdrop
            content
            toolbar
            if let note {
                Text(note)
                    .dsFont(12)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.72), in: Capsule())
                    .padding(.top, 64)
                    .transition(.opacity)
            }
        }
        .statusBarHidden(false)
        .onAppear {
            OrientationLock.shared.setLandscapeAllowed(true)
            prepareIfNeeded()
        }
        .onDisappear {
            OrientationLock.shared.setLandscapeAllowed(false)
        }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL {
                ShareSheet(items: [shareURL])
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - Content

    private var backdrop: some View {
        (colorScheme == .dark ? Color.black : Color.white)
            .ignoresSafeArea()
    }

    @ViewBuilder
    private var content: some View {
        if let source {
            WebCanvas(
                source: source,
                scrollEnabled: true,
                box: box,
                isLoading: $isLoading,
                errorText: $errorText,
                jsErrors: $jsErrors
            )
            .ignoresSafeArea(edges: .bottom)
        } else {
            ProgressView()
                .tint(colorScheme == .dark ? .white : .gray)
        }
    }

    private var source: WebCanvas.Source? {
        switch kind {
        case .html(let html):
            return .html(html)
        case .diagram:
            guard let pageURL else { return nil }
            return .file(pageURL, pageURL.deletingLastPathComponent())
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            glassButton(system: "xmark") {
                dismiss()
            }
            .accessibilityLabel("关闭")

            Spacer(minLength: 8)

            if jsErrors > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("\(jsErrors)")
                }
                .dsFont(11, weight: .semibold)
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(.thinMaterial, in: Capsule())
                .accessibilityLabel("页面有 \(jsErrors) 个错误")
            }

            if isExporting {
                ProgressView()
                    .controlSize(.small)
                    .padding(.horizontal, 8)
            }

            glassButton(system: "arrow.clockwise") {
                refresh()
            }
            .accessibilityLabel("重新运行")

            glassButton(system: "rotate.right") {
                OrientationLock.shared.toggle()
            }
            .accessibilityLabel("切换横竖屏")

            Menu {
                Button {
                    exportPDF()
                } label: {
                    Label("导出 PDF", systemImage: "doc.richtext")
                }
                Button {
                    exportImage()
                } label: {
                    Label("导出 JPG 长图", systemImage: "photo")
                }
                if case .diagram(let code) = kind {
                    Divider()
                    Button {
                        UIPasteboard.general.string = code
                        showNote("已复制源码")
                    } label: {
                        Label("复制 Mermaid 源码", systemImage: "text.alignleft")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .dsFont(14, weight: .semibold)
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(.thinMaterial, in: Circle())
            }
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    private func glassButton(system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .dsFont(14, weight: .semibold)
                .foregroundStyle(.primary)
                .frame(width: 36, height: 36)
                .background(.thinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func prepareIfNeeded() {
        guard case .diagram(let code) = kind else { return }
        pageURL = DiagramPage.prepare(code: code, dark: colorScheme == .dark)
    }

    private func refresh() {
        errorText = nil
        jsErrors = 0
        if let webView = box.webView {
            webView.reload()
        } else {
            prepareIfNeeded()
        }
    }

    private func exportPDF() {
        guard !isExporting, let webView = box.webView else { return }
        isExporting = true
        Task { @MainActor in
            let data = await ExportService.pdfData(from: webView)
            isExporting = false
            guard let data, let url = ExportService.writeTemporary(data, name: "DeepSeek", extension: "pdf") else {
                showNote("导出失败")
                return
            }
            shareURL = url
        }
    }

    private func exportImage() {
        guard !isExporting, let webView = box.webView else { return }
        isExporting = true
        Task { @MainActor in
            let image = await ExportService.image(from: webView)
            isExporting = false
            guard let image, let data = image.jpegData(compressionQuality: 0.92),
                  let url = ExportService.writeTemporary(data, name: "DeepSeek", extension: "jpg") else {
                showNote("导出失败")
                return
            }
            shareURL = url
        }
    }

    private func showNote(_ text: String) {
        withAnimation(.easeOut(duration: 0.15)) { note = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation(.easeIn(duration: 0.2)) { note = nil }
        }
    }
}
