import SwiftUI

/// PlayerController が保持する単一の PlayerSurfaceView を SwiftUI に埋め込む
struct VideoSurface: UIViewRepresentable {
    let surface: PlayerSurfaceView

    func makeUIView(context: Context) -> PlayerSurfaceView {
        surface
    }

    func updateUIView(_ uiView: PlayerSurfaceView, context: Context) {}
}

/// メディア表示領域。ピンチで拡大縮小、拡大中は X 軸（左右）のみドラッグ移動（Y 軸は完全固定）。
/// 倍率バッジ・テキスト等はメディアの上に一切重ねない。
struct MediaStageView: View {
    @EnvironmentObject private var player: PlayerController

    /// 全画面中のタップ通知など
    var onTap: () -> Void = {}
    /// 縦画面でメディア未選択時に一覧を開くボタンを表示する場合に指定
    var onOpenBrowser: (() -> Void)?

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offsetX: CGFloat = 0
    @State private var lastOffsetX: CGFloat = 0

    private let minScale: CGFloat = 1
    private let maxScale: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            mediaContent
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(scale)
                // Y 軸は常に 0（上下には一切動かさない）
                .offset(x: offsetX, y: 0)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(zoomAndPanGesture(width: width))
                .simultaneousGesture(TapGesture().onEnded { onTap() })
        }
        .background(Color.black)
        .onChange(of: player.currentItem?.id) { _, _ in
            resetZoom()
        }
    }

    // MARK: - コンテンツ

    @ViewBuilder
    private var mediaContent: some View {
        if let item = player.currentItem {
            if let message = player.errorMessage {
                errorView(message)
            } else {
                switch item.mediaKind {
                case .video:
                    VideoSurface(surface: player.surfaceView)
                case .audio:
                    audioPlaceholder(item)
                case .image:
                    if let image = player.image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    } else {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                    }
                case .none:
                    errorView(PlayerError.unsupportedFormat(item.resolvedExtension).localizedDescription)
                }
            }
        } else {
            emptyView
        }
    }

    private func audioPlaceholder(_ item: DriveItem) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note")
                .font(.system(size: 72, weight: .light))
                .foregroundStyle(.tint)
            Text(item.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .padding(.horizontal, 24)
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("再試行") { player.retry() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var emptyView: some View {
        VStack(spacing: 14) {
            Image(systemName: "play.rectangle.on.rectangle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)
            Text("ファイル一覧から動画・音声・画像を選択してください")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let onOpenBrowser {
                Button {
                    onOpenBrowser()
                } label: {
                    Label("ファイル一覧を開く", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - ジェスチャー

    private func zoomAndPanGesture(width: CGFloat) -> some Gesture {
        let magnify = MagnifyGesture()
            .onChanged { value in
                scale = min(max(lastScale * value.magnification, minScale), maxScale)
                offsetX = clampedOffsetX(offsetX, width: width)
            }
            .onEnded { _ in
                if scale <= 1.01 {
                    resetZoom()
                } else {
                    lastScale = scale
                    offsetX = clampedOffsetX(offsetX, width: width)
                    lastOffsetX = offsetX
                }
            }

        let pan = DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard scale > 1 else { return }
                // translation.height は意図的に無視（Y 軸固定）
                offsetX = clampedOffsetX(lastOffsetX + value.translation.width, width: width)
            }
            .onEnded { _ in
                lastOffsetX = offsetX
            }

        return SimultaneousGesture(magnify, pan)
    }

    /// 拡大後の余白範囲内に X 方向の移動量を制限
    private func clampedOffsetX(_ value: CGFloat, width: CGFloat) -> CGFloat {
        let limit = max(0, width * (scale - 1) / 2)
        return min(max(value, -limit), limit)
    }

    private func resetZoom() {
        scale = 1
        lastScale = 1
        offsetX = 0
        lastOffsetX = 0
    }
}
