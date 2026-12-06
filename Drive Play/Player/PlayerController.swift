import AVFoundation
import AVKit
import Combine
import CoreMedia
import MediaPlayer
import UIKit

nonisolated enum PlayerError: LocalizedError {
    case unsupportedFormat(String)
    case imageDecodeFailed
    case playbackFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "非対応の形式です（.\(ext)）。"
        case .imageDecodeFailed:
            return "画像をデコードできませんでした。"
        case .playbackFailed(let reason):
            return "再生に失敗しました: \(reason)"
        }
    }
}

/// 再生エンジン（AVPlayer / PiP / Now Playing / リモートコマンド / バックグラウンド再生）
@MainActor
final class PlayerController: NSObject, ObservableObject {
    nonisolated enum RepeatMode: CaseIterable {
        case off
        case one
        case all

        var next: RepeatMode {
            switch self {
            case .off: return .one
            case .one: return .all
            case .all: return .off
            }
        }

        var label: String {
            switch self {
            case .off: return "リピート: オフ"
            case .one: return "リピート: 1ファイル"
            case .all: return "リピート: フォルダ内全曲"
            }
        }
    }

    nonisolated struct RateOption: Hashable {
        let value: Float
        let label: String
    }

    static let rateOptions: [RateOption] = [
        RateOption(value: 1.0, label: "x1.0"),
        RateOption(value: 1.25, label: "x1.25"),
        RateOption(value: 1.5, label: "x1.5"),
        RateOption(value: 2.0, label: "x2.0"),
    ]
    static let holdRate: Float = 2.0
    static let skipInterval: Double = 10

    // MARK: - 公開状態

    @Published private(set) var currentItem: DriveItem?
    @Published private(set) var playlist: [DriveItem] = []
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var selectedRate: Float = 1.0
    @Published private(set) var isHolding2x = false
    @Published private(set) var repeatMode: RepeatMode = .off
    @Published private(set) var image: UIImage?
    @Published private(set) var isLoadingMedia = false
    /// メディアを表示できない致命的エラー（メディア領域にメディアの代わりに表示）
    @Published private(set) var errorMessage: String?
    /// 一時的なお知らせ（コントロール側に表示し、メディアには重ねない）
    @Published private(set) var noticeMessage: String?
    @Published private(set) var isPiPPossible = false
    @Published private(set) var isPiPActive = false

    let player = AVPlayer()
    let surfaceView = PlayerSurfaceView()

    // MARK: - 内部状態

    private let drive: DriveAPIClient
    private var pipController: AVPictureInPictureController?
    private var pipWillStart = false
    private var timeObserver: Any?
    private var cancellables = Set<AnyCancellable>()
    private var itemCancellables = Set<AnyCancellable>()
    private var loadTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var pendingSeek: Double?
    private var wasPausedBeforeHold = false
    private var lastRecoveryDate: Date?

    init(drive: DriveAPIClient) {
        self.drive = drive
        super.init()
        player.allowsExternalPlayback = true // AirPlay
        player.defaultRate = selectedRate
        surfaceView.playerLayer.player = player
        setupPictureInPicture()
        observePlayer()
        observeAppLifecycle()
        observeAudioSession()
        setupRemoteCommands()
        if let error = AppDelegate.audioSessionSetupError {
            showNotice(error)
        }
    }

    // MARK: - 派生プロパティ

    var currentKind: MediaKind? { currentItem?.mediaKind }

    /// 動画・音声（シーク・速度などの時間軸操作が可能）
    var canControlTimeline: Bool {
        (currentKind == .video || currentKind == .audio) && errorMessage == nil
    }

    var currentIndex: Int? {
        guard let currentItem else { return nil }
        return playlist.firstIndex(of: currentItem)
    }

    var hasPrevious: Bool {
        guard let index = currentIndex else { return false }
        return index > 0 || (repeatMode == .all && playlist.count > 1)
    }

    var hasNext: Bool {
        guard let index = currentIndex else { return false }
        return index < playlist.count - 1 || (repeatMode == .all && playlist.count > 1)
    }

    var selectedRateLabel: String {
        Self.rateOptions.first(where: { $0.value == selectedRate })?.label ?? String(format: "x%.2f", selectedRate)
    }

    private var effectiveRate: Float { isHolding2x ? Self.holdRate : selectedRate }

    // MARK: - メディア選択

    /// 一覧からメディアを選択（playlist は現在フォルダ内の対応メディア）
    func select(_ item: DriveItem, in list: [DriveItem]) {
        var media = list.filter { $0.mediaKind != nil }
        if !media.contains(item) { media.append(item) }
        playlist = media
        lastRecoveryDate = nil
        load(item, autoplay: true)
    }

    func retry() {
        guard let item = currentItem else { return }
        lastRecoveryDate = nil
        load(item, autoplay: true, startAt: currentTime, forceRefreshToken: true)
    }

    /// 再生停止・状態クリア（サインアウト時など）
    func stop() {
        loadTask?.cancel()
        itemCancellables.removeAll()
        if isHolding2x { isHolding2x = false }
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentItem = nil
        playlist = []
        image = nil
        errorMessage = nil
        isLoadingMedia = false
        currentTime = 0
        duration = 0
        updateNowPlaying()
    }

    private func load(_ item: DriveItem, autoplay: Bool, startAt: Double = 0, forceRefreshToken: Bool = false) {
        loadTask?.cancel()
        itemCancellables.removeAll()
        if isHolding2x { isHolding2x = false }
        player.pause()
        player.replaceCurrentItem(with: nil)

        currentItem = item
        errorMessage = nil
        image = nil
        currentTime = startAt
        duration = 0
        pendingSeek = startAt > 0 ? startAt : nil

        guard let kind = item.mediaKind else {
            errorMessage = PlayerError.unsupportedFormat(item.resolvedExtension).localizedDescription
            updateNowPlaying()
            return
        }

        isLoadingMedia = true
        updateNowPlaying()

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                switch kind {
                case .image:
                    let data = try await self.drive.downloadData(fileID: item.id)
                    try Task.checkCancellation()
                    guard let image = UIImage(data: data) else { throw PlayerError.imageDecodeFailed }
                    self.image = image
                    self.isLoadingMedia = false
                    self.updateNowPlaying()

                case .video, .audio:
                    let token = try await self.drive.accessToken(forceRefresh: forceRefreshToken)
                    try Task.checkCancellation()
                    let playerItem = AVPlayerItem(asset: self.makeAsset(for: item, token: token))
                    playerItem.audioTimePitchAlgorithm = .spectral
                    self.observePlayerItem(playerItem)
                    self.player.replaceCurrentItem(with: playerItem)
                    self.isLoadingMedia = false
                    if autoplay { self.play() }
                }
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                self.isLoadingMedia = false
                self.errorMessage = error.localizedDescription
                self.updateNowPlaying()
            }
        }
    }

    private func makeAsset(for item: DriveItem, token: String) -> AVURLAsset {
        var options: [String: Any] = [
            // 注意: 公開ドキュメント未記載のキー（広く利用されているが非公式）。実機で動作確認すること。
            "AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(token)"],
        ]
        if let mime = item.streamingMIMEType {
            options[AVURLAssetOverrideMIMETypeKey] = mime
        }
        return AVURLAsset(url: drive.mediaURL(fileID: item.id), options: options)
    }

    private func observePlayerItem(_ item: AVPlayerItem) {
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                guard let self, let item else { return }
                switch status {
                case .readyToPlay:
                    self.updateDuration(from: item)
                    if let seek = self.pendingSeek {
                        self.pendingSeek = nil
                        self.seek(to: seek)
                    }
                    self.updateNowPlaying()
                case .failed:
                    self.handlePlaybackFailure(item.error)
                default:
                    break
                }
            }
            .store(in: &itemCancellables)

        item.publisher(for: \.duration)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                guard let self, let item else { return }
                self.updateDuration(from: item)
            }
            .store(in: &itemCancellables)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.handlePlaybackEnded() }
            .store(in: &itemCancellables)

        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self?.handlePlaybackFailure(error)
            }
            .store(in: &itemCancellables)
    }

    private func updateDuration(from item: AVPlayerItem) {
        let seconds = item.duration.seconds
        duration = seconds.isFinite && seconds > 0 ? seconds : 0
    }

    /// アクセストークン失効等による失敗時、1 回だけトークンを更新して同じ位置から復帰する
    private func handlePlaybackFailure(_ error: Error?) {
        guard let item = currentItem, item.mediaKind == .video || item.mediaKind == .audio else { return }
        let reason = error?.localizedDescription ?? "不明なエラー"
        let now = Date()
        if let last = lastRecoveryDate, now.timeIntervalSince(last) < 60 {
            errorMessage = PlayerError.playbackFailed(reason).localizedDescription
            updateNowPlaying()
            return
        }
        lastRecoveryDate = now
        showNotice("再生エラーのため再接続しています…（\(reason)）")
        load(item, autoplay: true, startAt: currentTime, forceRefreshToken: true)
    }

    private func handlePlaybackEnded() {
        switch repeatMode {
        case .one:
            seek(to: 0)
            play()
        case .all:
            advanceToNextPlayable()
        case .off:
            updateNowPlaying()
        }
    }

    /// リピート「全曲」時: 次の動画/音声へ（画像はスキップ、末尾の次は先頭）
    private func advanceToNextPlayable() {
        guard let index = currentIndex, !playlist.isEmpty else { return }
        for offset in 1...playlist.count {
            let candidate = playlist[(index + offset) % playlist.count]
            if candidate.mediaKind == .video || candidate.mediaKind == .audio {
                if candidate == currentItem {
                    seek(to: 0)
                    play()
                } else {
                    load(candidate, autoplay: true)
                }
                return
            }
        }
    }

    // MARK: - 再生操作

    func play() {
        guard canControlTimeline, player.currentItem != nil else { return }
        activateAudioSession()
        if duration > 0, currentTime >= duration - 0.3 {
            seek(to: 0)
        }
        player.playImmediately(atRate: effectiveRate)
    }

    func pause() {
        player.pause()
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func next() {
        guard let index = currentIndex, !playlist.isEmpty else { return }
        if index < playlist.count - 1 {
            load(playlist[index + 1], autoplay: true)
        } else if repeatMode == .all, playlist.count > 1 {
            load(playlist[0], autoplay: true)
        }
    }

    func previous() {
        guard let index = currentIndex, !playlist.isEmpty else { return }
        if index > 0 {
            load(playlist[index - 1], autoplay: true)
        } else if repeatMode == .all, playlist.count > 1 {
            load(playlist[playlist.count - 1], autoplay: true)
        }
    }

    func skip(by seconds: Double) {
        guard canControlTimeline else { return }
        var target = currentTime + seconds
        if duration > 0 { target = min(target, duration) }
        seek(to: max(0, target))
    }

    func seek(to seconds: Double) {
        guard player.currentItem != nil else { return }
        let target = max(0, seconds)
        currentTime = target
        let time = CMTime(seconds: target, preferredTimescale: 600)
        Task { [weak self] in
            guard let self else { return }
            _ = await self.player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
            self.updateNowPlaying()
        }
    }

    func setRate(_ rate: Float) {
        selectedRate = rate
        player.defaultRate = rate
        if isPlaying && !isHolding2x {
            player.rate = rate
        }
        updateNowPlaying()
    }

    /// 2x Hold: 押下開始
    func beginHold() {
        guard canControlTimeline, !isHolding2x else { return }
        wasPausedBeforeHold = !isPlaying
        isHolding2x = true
        activateAudioSession()
        player.playImmediately(atRate: Self.holdRate)
        updateNowPlaying()
    }

    /// 2x Hold: 指を離した
    func endHold() {
        guard isHolding2x else { return }
        isHolding2x = false
        if wasPausedBeforeHold {
            player.pause()
        } else if isPlaying {
            player.rate = selectedRate
        }
        updateNowPlaying()
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next
    }

    // MARK: - Picture in Picture

    private func setupPictureInPicture() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let controller: AVPictureInPictureController? = AVPictureInPictureController(playerLayer: surfaceView.playerLayer)
        guard let controller else { return }
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        pipController = controller

        controller.publisher(for: \.isPictureInPicturePossible)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isPiPPossible = $0 }
            .store(in: &cancellables)

        controller.publisher(for: \.isPictureInPictureActive)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isPiPActive = $0 }
            .store(in: &cancellables)
    }

    func togglePictureInPicture() {
        guard let pip = pipController else {
            showNotice("この端末はピクチャインピクチャに対応していません。")
            return
        }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            activateAudioSession()
            pip.startPictureInPicture()
        } else {
            showNotice("現在ピクチャインピクチャを開始できません（動画の再生準備が完了しているか確認してください）。")
        }
    }

    // MARK: - 監視

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self else { return }
            MainActor.assumeIsolated {
                let seconds = time.seconds
                if seconds.isFinite, self.pendingSeek == nil {
                    self.currentTime = seconds
                }
            }
        }

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.isPlaying = status != .paused
                self.isBuffering = status == .waitingToPlayAtSpecifiedRate
                self.updateNowPlaying()
            }
            .store(in: &cancellables)

        player.publisher(for: \.rate)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateNowPlaying() }
            .store(in: &cancellables)
    }

    private func observeAppLifecycle() {
        // 動画はバックグラウンド移行時に自動停止されるため、PiP 中でなければレイヤーから切り離して音声再生を継続する
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let pipRunning = self.pipWillStart || (self.pipController?.isPictureInPictureActive ?? false)
                if self.currentKind == .video, !pipRunning {
                    self.surfaceView.playerLayer.player = nil
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.surfaceView.playerLayer.player == nil {
                    self.surfaceView.playerLayer.player = self.player
                }
            }
            .store(in: &cancellables)
    }

    private func observeAudioSession() {
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self,
                      let info = notification.userInfo,
                      let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
                if type == .ended,
                   let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                   AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume) {
                    self.play()
                }
            }
            .store(in: &cancellables)
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            if session.category != .playback {
                try session.setCategory(.playback, mode: .moviePlayback, options: [])
            }
            try session.setActive(true)
        } catch {
            showNotice("オーディオセッションを有効化できません（バックグラウンド再生に影響します）: \(error.localizedDescription)")
        }
    }

    private func showNotice(_ message: String) {
        noticeMessage = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.noticeMessage = nil
        }
    }

    // MARK: - ロック画面 / コントロールセンター

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.previous() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: Self.skipInterval)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(by: PlayerController.skipInterval) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: Self.skipInterval)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.skip(by: -PlayerController.skipInterval) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            MainActor.assumeIsolated { self?.seek(to: position) }
            return .success
        }
    }

    private func updateNowPlaying() {
        let infoCenter = MPNowPlayingInfoCenter.default()
        guard let item = currentItem else {
            infoCenter.nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [MPMediaItemPropertyTitle: item.name]
        if canControlTimeline {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
            info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(player.rate) : 0.0
            info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = Double(selectedRate)
            let mediaType: MPNowPlayingInfoMediaType = currentKind == .video ? .video : .audio
            info[MPNowPlayingInfoPropertyMediaType] = mediaType.rawValue
        }
        infoCenter.nowPlayingInfo = info
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PlayerController: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.pipWillStart = true }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.pipWillStart = false }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.pipWillStart = false
            // バックグラウンドで PiP が閉じられた場合も音声再生を継続できるよう、復帰時に再接続される
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.pipWillStart = false
            self.showNotice("ピクチャインピクチャを開始できませんでした: \(message)")
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}
