import SwiftUI
import UIKit

/// 聊天流里的图卡：静态缩略图，整张缩放显示；点“展开”进入可缩放的全屏。
struct DiagramBlockView: View {
    var code: String

    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?
    @State private var failed = false
    @State private var showFull = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 430, alignment: .center)
                        .padding(10)
                } else if failed {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .dsFont(20)
                            .foregroundStyle(.secondary)
                        Text("点开查看这张图")
                            .dsFont(12)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 120)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .frame(height: 140)
                }
            }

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
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.7)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.tap()
            showFull = true
        }
        .task(id: cacheKey) {
            await load()
        }
        .fullScreenCover(isPresented: $showFull) {
            VisualViewer(kind: .diagram(code))
        }
    }

    private var cacheKey: String {
        "\(colorScheme == .dark ? "d" : "l")-\(code.hashValue)"
    }

    private func load() async {
        guard image == nil else { return }
        failed = false
        let width = UIScreen.main.bounds.width - 56
        let rendered = await DiagramThumbnailStore.shared.image(
            for: code,
            dark: colorScheme == .dark,
            width: width
        )
        if let rendered {
            image = rendered
        } else {
            failed = true
        }
    }
}
