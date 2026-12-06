import SwiftUI

/// ルートレイアウト
/// - 横画面: ヘッダー / [左: ファイル一覧 約30% | 右: メディア + フローティングコントロール 約70%]
/// - 縦画面: ヘッダー → メディア → 最下部コントロールパネル（縦積み・重なりなし）
/// - 全画面: メディアのみ（タップで解除オーバーレイを一時表示）
///
/// MediaStageView は常に同じ構造位置に置き、縦横・全画面切替でビューの同一性（= 動画レイヤー）を維持する。
struct RootView: View {
    @EnvironmentObject private var auth: GoogleAuthService
    @EnvironmentObject private var browser: DriveBrowserModel
    @EnvironmentObject private var player: PlayerController

    @State private var isFullscreen = false
    @State private var showsBrowserSheet = false
    @State private var showsExitOverlay = false
    @State private var overlayHideTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let sidebarWidth = (geo.size.width * 0.3).rounded()
            let stageWidth = isLandscape && !isFullscreen ? geo.size.width - sidebarWidth : geo.size.width

            VStack(spacing: 0) {
                if !isFullscreen {
                    HeaderView(showsBrowserButton: !isLandscape) {
                        showsBrowserSheet = true
                    }
                }

                HStack(spacing: 0) {
                    if isLandscape && !isFullscreen {
                        FileBrowserView()
                            .frame(width: sidebarWidth)
                        Divider()
                    }

                    VStack(spacing: 0) {
                        MediaStageView(
                            onTap: handleStageTap,
                            onOpenBrowser: isLandscape ? nil : { showsBrowserSheet = true }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if !isFullscreen {
                            ControlBarView(
                                style: isLandscape ? .floating : .panel,
                                isLandscape: isLandscape,
                                availableWidth: stageWidth,
                                isFullscreen: $isFullscreen
                            )
                        }
                    }
                }
            }
            .onChange(of: isLandscape) { _, landscape in
                if landscape { showsBrowserSheet = false }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea(isFullscreen ? SafeAreaRegions.all : [], edges: .all)
        .overlay(alignment: .topTrailing) {
            if isFullscreen && showsExitOverlay {
                exitFullscreenOverlay
                    .transition(.opacity)
            }
        }
        .statusBarHidden(isFullscreen)
        .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        .sheet(isPresented: $showsBrowserSheet) {
            NavigationStack {
                FileBrowserView(onMediaSelected: { showsBrowserSheet = false })
                    .navigationTitle("ファイル")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { showsBrowserSheet = false }
                        }
                    }
            }
            .environmentObject(auth)
            .environmentObject(browser)
            .environmentObject(player)
            .preferredColorScheme(.dark)
        }
        .onChange(of: isFullscreen) { _, fullscreen in
            if !fullscreen {
                overlayHideTask?.cancel()
                showsExitOverlay = false
            }
        }
        .task(id: auth.state) {
            switch auth.state {
            case .signedIn:
                if !browser.hasLoaded && !browser.isLoading { browser.reload() }
            case .signedOut, .notConfigured:
                player.stop()
                browser.reset()
            case .signingIn:
                break
            }
        }
    }

    // MARK: - 全画面

    private var exitFullscreenOverlay: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isFullscreen = false }
        } label: {
            Label("全画面を解除", systemImage: "arrow.down.right.and.arrow.up.left")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(20)
    }

    private func handleStageTap() {
        guard isFullscreen else { return }
        withAnimation(.easeInOut(duration: 0.2)) { showsExitOverlay = true }
        overlayHideTask?.cancel()
        overlayHideTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { showsExitOverlay = false }
        }
    }
}
