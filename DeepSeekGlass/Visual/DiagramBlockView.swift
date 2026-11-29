import SwiftUI

/// 聊天流里的图卡：先渲染一张限高的预览，点“展开”进全屏。
struct DiagramBlockView: View {
    var code: String

    @Environment(\.colorScheme) private var colorScheme
    @State private var pageURL: URL?
    @State private var box = WebViewBox()
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var jsErrors = 0
    @State private var showFull = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let pageURL {
                    WebCanvas(
                        source: .file(pageURL, pageURL.deletingLastPathComponent()),
                        scrollEnabled: false,
                        box: box,
                        fitContent: true,
                        isLoading: $isLoading,
                        errorText: $errorText,
                        jsErrors: $jsErrors
                    )
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 240)
            .clipped()
            .background(Color.primary.opacity(0.03))

            Button {
                Haptics.tap()
                showFull = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                    Text("展开")
                }
                .dsFont(11, weight: .medium)
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(.thinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityLabel("全屏查看")
        }
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.7)
        }
        .onAppear(perform: prepare)
        .onChange(of: colorScheme) { _, _ in
            prepare()
        }
        .fullScreenCover(isPresented: $showFull) {
            VisualViewer(kind: .diagram(code))
        }
    }

    private func prepare() {
        pageURL = DiagramPage.prepare(code: code, dark: colorScheme == .dark)
    }
}
