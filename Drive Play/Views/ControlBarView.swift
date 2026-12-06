import SwiftUI

/// 再生コントロール。
/// - `.panel`: 縦画面の最下部専用パネル（メディアと重ならない）
/// - `.floating`: 横画面右ペイン下部のフローティングカード（メディア領域の外に配置）
struct ControlBarView: View {
    enum Style {
        case panel
        case floating
    }

    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var orientation: OrientationManager

    let style: Style
    let isLandscape: Bool
    /// コントロールが使える横幅（RootView が算出）。狭い場合は 2 段構成にする
    let availableWidth: CGFloat
    @Binding var isFullscreen: Bool

    private var isCompact: Bool { availableWidth < 680 }

    var body: some View {
        content(compact: isCompact)
            .padding(.horizontal, style == .floating ? 16 : 12)
            .padding(.vertical, 10)
            .background(background)
            .padding(style == .floating ? 12 : 0)
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .panel:
            Color(white: 0.08)
                .overlay(alignment: .top) { Divider() }
                .ignoresSafeArea(edges: .bottom)
        case .floating:
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08))
                )
        }
    }

    private func content(compact: Bool) -> some View {
        VStack(spacing: 4) {
            infoRow
            SeekBar()
            if compact {
                transportButtons
                    .frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    optionButtonsWithoutFullscreen
                    Spacer(minLength: 4)
                    fullscreenButton // 最右端
                }
            } else {
                HStack(spacing: 6) {
                    transportButtons
                    Spacer(minLength: 12)
                    optionButtonsWithoutFullscreen
                    fullscreenButton // 最右端
                }
            }
        }
    }

    // MARK: - 情報行（ファイル名・お知らせ）※メディアの上ではなくコントロール内に表示

    private var infoRow: some View {
        HStack(spacing: 8) {
            if let notice = player.noticeMessage ?? orientation.lastError {
                Image(systemName: "info.circle.fill").foregroundStyle(.orange)
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else if let item = player.currentItem {
                if player.isBuffering || player.isLoadingMedia {
                    ProgressView().controlSize(.mini)
                }
                Text(item.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("未選択")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 22)
    }

    // MARK: - 再生系ボタン

    private var transportButtons: some View {
        HStack(spacing: 6) {
            ControlIconButton(systemName: "backward.end.fill", label: "前のメディア") {
                player.previous()
            }
            .disabled(!player.hasPrevious)

            ControlIconButton(systemName: "gobackward.10", label: "10秒戻す") {
                player.skip(by: -PlayerController.skipInterval)
            }
            .disabled(!player.canControlTimeline)

            ControlIconButton(
                systemName: player.isPlaying ? "pause.fill" : "play.fill",
                label: player.isPlaying ? "一時停止" : "再生",
                size: 26,
                isProminent: true
            ) {
                player.togglePlayPause()
            }
            .disabled(!player.canControlTimeline)

            ControlIconButton(systemName: "goforward.10", label: "10秒スキップ") {
                player.skip(by: PlayerController.skipInterval)
            }
            .disabled(!player.canControlTimeline)

            ControlIconButton(systemName: "forward.end.fill", label: "次のメディア") {
                player.next()
            }
            .disabled(!player.hasNext)
        }
    }

    // MARK: - オプション系ボタン（2x Hold → 倍速 → リピート → 回転 → PiP）

    private var optionButtonsWithoutFullscreen: some View {
        HStack(spacing: 6) {
            HoldToBoostButton()   // 倍速設定ボタンの左側
            SpeedMenuButton()     // 2x Hold の右側

            ControlIconButton(
                systemName: player.repeatMode == .one ? "repeat.1" : "repeat",
                label: player.repeatMode.label,
                isActive: player.repeatMode != .off
            ) {
                player.cycleRepeatMode()
            }

            ControlIconButton(
                systemName: "rotate.right",
                label: orientation.isLocked ? "画面回転（固定中・長押しで自動回転）" : "画面回転",
                isActive: orientation.isLocked
            ) {
                orientation.toggle(currentlyLandscape: isLandscape)
            }
            .contextMenu {
                Button {
                    orientation.releaseLock()
                } label: {
                    Label("自動回転に戻す", systemImage: "arrow.triangle.2.circlepath")
                }
            }

            ControlIconButton(
                systemName: player.isPiPActive ? "pip.exit" : "pip.enter",
                label: player.isPiPActive ? "ピクチャインピクチャを終了" : "ピクチャインピクチャ",
                isActive: player.isPiPActive
            ) {
                player.togglePictureInPicture()
            }
            .disabled(player.currentKind != .video || !(player.isPiPPossible || player.isPiPActive))
        }
    }

    private var fullscreenButton: some View {
        ControlIconButton(
            systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
            label: isFullscreen ? "全画面を解除" : "全画面表示"
        ) {
            withAnimation(.easeInOut(duration: 0.2)) { isFullscreen.toggle() }
        }
    }
}

// MARK: - 部品

struct ControlIconButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 18
    var isActive = false
    var isProminent = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .frame(width: isProminent ? 50 : 40, height: isProminent ? 50 : 40)
                .foregroundStyle(isActive ? Color.accentColor : Color.white)
                .background(
                    Circle().fill(isProminent ? Color.white.opacity(0.14) : (isActive ? Color.accentColor.opacity(0.18) : Color.clear))
                )
                .opacity(isEnabled ? 1 : 0.35)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 押している間だけ 2.0x 再生（離すと元の速度）。
/// @GestureState により、ジェスチャーがキャンセルされた場合も確実に元へ戻る。
struct HoldToBoostButton: View {
    @EnvironmentObject private var player: PlayerController
    @GestureState private var isPressing = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Text("2x Hold")
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .foregroundStyle(player.isHolding2x ? Color.black : Color.white)
            .background(
                Capsule().fill(player.isHolding2x ? Color.accentColor : Color.white.opacity(0.12))
            )
            .opacity(player.canControlTimeline ? 1 : 0.35)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressing) { _, state, _ in state = true }
            )
            .onChange(of: isPressing) { _, pressing in
                if pressing {
                    player.beginHold()
                } else {
                    player.endHold()
                }
            }
            .allowsHitTesting(player.canControlTimeline)
            .accessibilityLabel("押している間 2 倍速")
    }
}

/// 倍速設定（x1.0 / x1.25 / x1.5 / x2.0）
struct SpeedMenuButton: View {
    @EnvironmentObject private var player: PlayerController

    var body: some View {
        Menu {
            ForEach(PlayerController.rateOptions, id: \.self) { option in
                Button {
                    player.setRate(option.value)
                } label: {
                    if option.value == player.selectedRate {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            Text(player.selectedRateLabel)
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .padding(.horizontal, 10)
                .frame(minWidth: 52)
                .frame(height: 34)
                .foregroundStyle(player.selectedRate == 1.0 ? Color.white : Color.accentColor)
                .background(Capsule().strokeBorder(Color.white.opacity(0.3)))
        }
        .disabled(!player.canControlTimeline)
        .accessibilityLabel("再生速度 \(player.selectedRateLabel)")
    }
}

/// シークバー（経過時間 / スライダー / 総時間）
struct SeekBar: View {
    @EnvironmentObject private var player: PlayerController
    @State private var isEditing = false
    @State private var editValue: Double = 0

    var body: some View {
        let upper = max(player.duration, 1)
        HStack(spacing: 10) {
            Text(Self.format(isEditing ? editValue : player.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
            Slider(
                value: Binding(
                    get: { isEditing ? editValue : min(player.currentTime, upper) },
                    set: { editValue = $0 }
                ),
                in: 0...upper,
                onEditingChanged: { editing in
                    if editing {
                        editValue = player.currentTime
                        isEditing = true
                    } else {
                        player.seek(to: editValue)
                        isEditing = false
                    }
                }
            )
            Text(Self.format(player.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .frame(height: 32)
        .disabled(!player.canControlTimeline || player.duration <= 0)
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
