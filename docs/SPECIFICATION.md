# Drive Play 詳細仕様書

- 文書バージョン: 1.1（フェーズ1 / 既存 Xcode プロジェクト流用版）
- 最終更新: 2026-12-06（JST / Asia/Tokyo）
- 対象アプリバージョン: 1.0.1

---

## 1. 目的・前提

| 項目 | 内容 |
| --- | --- |
| 目的 | Google ドライブ内の動画・音声・画像を、操作しやすい専用プレイヤーで閲覧・再生する |
| 利用者 | 開発者本人のみ（個人専用。App Store 公開・一般配布なし） |
| 対応 OS | iOS / iPadOS 27.2 以降（Xcode プロジェクトの Minimum Deployments） |
| 対応端末 | iPhone / iPad（Universal） |
| 開発環境 | Windows 11 + Antigravity（`C:\dev\Drive-Play` で編集） → GitHub `https://github.com/lldkinn9/Drive-Play.git`（`main`） → M2 MacBook + Xcode（`git pull` → `Drive Play.xcodeproj` で実機ビルド） |
| Bundle Identifier | `com.lldkinn9.Drive-Play` |
| 料金 | 開発・運用ともに 0 円（Google Cloud は無料枠のみ。課金アカウント不要） |
| 外観 | ダークモード固定 |

## 2. 技術スタック

| 層 | 採用技術 |
| --- | --- |
| UI | SwiftUI（一部 UIKit: `AVPlayerLayer` ホスト用 `UIViewRepresentable`） |
| 再生 | AVFoundation（`AVPlayer` / `AVURLAsset`）、AVKit（`AVPictureInPictureController`） |
| ロック画面・リモート操作 | MediaPlayer（`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`） |
| 認証 | OAuth 2.0 Authorization Code + PKCE（`ASWebAuthenticationSession`）、Keychain 保存 |
| API | Google Drive API v3（REST、`URLSession`） |
| Xcode プロジェクト | Mac で作成した `Drive Play.xcodeproj` を流用（ソースはフォルダ同期参照で自動登録。XcodeGen は不使用） |
| Swift 設定 | Swift 5 モード、既定アクター分離 `MainActor`、Approachable Concurrency、Member Import Visibility（テンプレート既定値） |
| バージョン管理 | `package.json` + `scripts/bump-version.js`（`npm run version:bump`。`package.json` / `Version.xcconfig` / `project.xcproj` を同期） |
| 外部ライブラリ | **なし**（追加のメディアライブラリ・SDK は使用しない） |

## 3. ディレクトリ構成

```
Drive-Play/                    # C:\dev\Drive-Play（Git 作業コピー）
├── GEMINI.md                  # 開発ルール（厳守）
├── README.md                  # GCP / Mac セットアップ手順
├── PROJECT_STATE.md           # 現在の状態・進捗・更新履歴
├── package.json               # バージョンの正（npm scripts）
├── .gitignore                 # Secrets.xcconfig / xcuserdata 等を除外
├── scripts/
│   ├── bump-version.js        # バージョン自動更新（3 か所同期）
│   └── generate_app_icon.py   # アプリアイコン生成スクリプト（Pillow）
├── Config/                    # ※同期フォルダ「Drive Play/」の外（リソースに含めない）
│   ├── App.xcconfig           # ターゲットのベース設定（Version / Secrets を include）
│   ├── Version.xcconfig       # MARKETING_VERSION / CURRENT_PROJECT_VERSION（自動更新）
│   ├── DrivePlay-Info.plist   # 追加 Info.plist（INFOPLIST_FILE。生成キーとマージ）
│   └── Secrets.example.xcconfig  # 個人設定テンプレート（→ Secrets.xcconfig、Git 管理外）
├── docs/
│   └── SPECIFICATION.md       # 本書
├── Drive Play.xcodeproj/      # Mac で作成（project.xcproj）
└── Drive Play/                # フォルダ同期参照（配下は自動でターゲットに含まれる）
    ├── Drive_PlayApp.swift    # @main（依存オブジェクトの生成）
    ├── ContentView.swift      # RootView を表示
    ├── App/                   # AppDelegate・設定・画面回転
    ├── Auth/                  # OAuth / PKCE / Keychain
    ├── Drive/                 # Drive API クライアント・モデル・ブラウザ状態
    ├── Player/                # 再生エンジン・PiP・Now Playing
    ├── Views/                 # SwiftUI 画面
    └── Assets.xcassets        # AppIcon（1024px）/ AccentColor
```

Google ドライブ側 `G:\マイドライブ\アプリ開発\iOS APP\Drive Play` はドキュメント・`Secrets.xcconfig` バックアップ共有用（`.git` なし）。

### 3.1 ビルド設定の注入経路

```
Config/Secrets.xcconfig (GOOGLE_CLIENT_ID)
   └─ include ← Config/App.xcconfig ← ターゲット「Drive Play」の Based on Configuration File（Mac で初回のみ設定）
        └─ $(GOOGLE_CLIENT_ID) → Config/DrivePlay-Info.plist の GoogleClientID → アプリが実行時に参照
```

## 4. Google ドライブ連携

### 4.1 認証（OAuth 2.0）

| 項目 | 仕様 |
| --- | --- |
| クライアント種別 | GCP の「iOS」タイプ OAuth クライアント（クライアントシークレットなし） |
| フロー | Authorization Code + PKCE（S256）+ `state` 検証 |
| 認可エンドポイント | `https://accounts.google.com/o/oauth2/v2/auth` |
| トークンエンドポイント | `https://oauth2.googleapis.com/token` |
| リダイレクト URI | `com.googleusercontent.apps.<クライアントIDの前半>:/oauth2redirect`（クライアントIDから自動算出） |
| スコープ | `https://www.googleapis.com/auth/drive.readonly`（読み取り専用） |
| 追加パラメータ | `access_type=offline`, `prompt=consent`（リフレッシュトークン確実取得） |
| リフレッシュトークン保存 | Keychain（`kSecClassGenericPassword`、`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`） |
| アクセストークン | メモリ保持のみ。有効期限 120 秒前に自動リフレッシュ。同時リフレッシュは 1 本に集約 |
| 失効時 | `invalid_grant` を受けたら Keychain を削除し、サインアウト状態にして再ログインを促す（黙って失敗させない） |
| サインアウト | 確認ダイアログ → Keychain 削除 → `https://oauth2.googleapis.com/revoke` でトークン取り消し |
| 本番モード運用 | OAuth 同意画面の公開ステータスを「本番環境（In production）」にする。「テスト」状態ではリフレッシュトークンが 7 日で失効するため |
| 設定未完了時 | `GOOGLE_CLIENT_ID` 未設定なら「未設定」状態を明示表示し、サインイン不可とする（ダミー動作禁止） |

> 個人利用の未審査アプリのため、サインイン時に Google の「このアプリは Google で確認されていません」警告が表示される想定。
> 「詳細」→「（安全ではないページ）に移動」で続行する。審査（有料の場合あり）は行わない。

### 4.2 Drive API v3 利用

| 機能 | リクエスト |
| --- | --- |
| フォルダ内一覧 | `GET /drive/v3/files?q='<folderId>' in parents and trashed = false&orderBy=folder,name_natural` |
| マイドライブ直下 | `<folderId>` = `root` |
| 共有アイテム | `q=sharedWithMe = true and trashed = false` |
| 検索 | `q=name contains '<語句>' and trashed = false`（`'` と `\` はエスケープ） |
| 共通 | `fields=nextPageToken,files(id,name,mimeType,size,fileExtension,modifiedTime)`, `pageSize=1000`, `supportsAllDrives=true`, `includeItemsFromAllDrives=true`、`nextPageToken` で全ページ取得 |
| ストリーミング | `GET /drive/v3/files/<id>?alt=media&supportsAllDrives=true` を `AVURLAsset` に渡す |
| 画像取得 | 同 URL を `URLSession` で `Authorization: Bearer` 付き取得 → `UIImage` |
| 401 応答 | トークンを強制リフレッシュして 1 回だけ再試行 |

### 4.3 ストリーミング再生

- `AVURLAsset(url:options:)` に `AVURLAssetHTTPHeaderFieldsKey: ["Authorization": "Bearer <token>"]` を指定。
  - 注意: `AVURLAssetHTTPHeaderFieldsKey` は Apple の公開ドキュメントに記載のないキー（広く使われているが非公式）。実機での動作確認が必要。
- Drive の URL には拡張子がないため、`AVURLAssetOverrideMIMETypeKey`（iOS 17+）で拡張子から算出した MIME タイプを指定。
- アクセストークン（約 1 時間有効）が再生途中で失効して読み込みに失敗した場合、トークンを強制リフレッシュし、同じ再生位置からアイテムを再作成して 1 回だけ自動復帰する（60 秒以内の連続失敗は復帰せずエラー表示）。

### 4.4 対応形式

一覧には **フォルダと下記拡張子のファイルのみ** を表示する（非対応形式は非表示）。

| 種別 | 拡張子 | 再生/表示 |
| --- | --- | --- |
| 動画 | `mp4`, `mov`, `m4v` | AVPlayer |
| 音声 | `mp3`, `m4a`, `wav`, `aac` | AVPlayer |
| 画像 | `jpg`（`jpeg` を含む）, `png`, `heic`, `webp` | UIImage |

- Google ドキュメント等のネイティブ形式・ショートカットは対象外。

## 5. 画面仕様（ダークモード固定）

### 5.1 共通ヘッダー

- 左: （縦画面のみ）ファイル一覧ボタン、アプリ名「Drive Play」
- 右: アカウントメニュー（サインアウト）、**右端にバージョン表記 `vX.Y.Z` を小さく常時表示**（`CFBundleShortVersionString` から取得）
- 全画面表示中は非表示

### 5.2 横画面レイアウト（幅 > 高さ、主に iPad）

```
┌───────────────────────── ヘッダー ─────────────────── v1.0.0 ┐
│ ファイル一覧（約30%） │ メディア表示領域（約70%）              │
│                       │                                        │
│                       ├────────────────────────────────────────┤
│                       │ ╭ フローティングコントロールバー ────╮ │
│                       │ ╰────────────────────────────────────╯ │
└───────────────────────┴────────────────────────────────────────┘
```

- フローティングコントロールバーは右ペイン下部に角丸カードとして配置し、**メディア表示領域には重ねない**。

### 5.3 縦画面レイアウト（iPhone / iPad）

```
┌──────── ヘッダー ──────── v1.0.0 ┐
│                                   │
│        メディア表示領域           │
│                                   │
├───────────────────────────────────┤
│   専用コントロールパネル（最下部）│
└───────────────────────────────────┘
```

- 上から「ヘッダー → メディア表示領域 → コントロールパネル」の縦積み。**メディアとコントロールは絶対に重ならない**。
- ファイル一覧はヘッダーのフォルダボタンからシートで表示。メディア選択時にシートを自動で閉じる。

### 5.4 メディア表示領域

- 倍率バッジ・ファイル名・時刻等のテキストを **メディアの上に一切重ねない**。
  - ファイル名・再生時間はコントロールバー／パネル側に表示する。
- 音声ファイル再生中はメディア領域に音符アイコンとファイル名を表示（メディア映像が存在しないため、重ね表示には該当しない）。
- エラー時はメディアの代わりにエラー内容と「再試行」ボタンを表示（成功したフリをしない）。

### 5.5 全画面表示

- コントロールバー最右端のボタンで切替。
- ヘッダー・サイドバー・コントロールをすべて非表示にし、メディアのみを表示（ステータスバー・ホームインジケータも隠す）。
- 全画面中に画面をタップすると「全画面を解除」ボタンのオーバーレイを 3 秒間表示（本仕様で唯一許可されるメディア上の表示）。

## 6. コントロール仕様

### 6.1 ボタン一覧と配置

| # | ボタン | 動作 |
| --- | --- | --- |
| 1 | ⏮ 前へ | プレイリスト（現在フォルダ内の対応メディア）のひとつ前へ。リピート「全曲」時は先頭→末尾へ循環 |
| 2 | ⏪ 10秒戻し | 現在位置 −10 秒 |
| 3 | ▶︎/⏸ 再生/一時停止 | トグル |
| 4 | ⏩ 10秒スキップ | 現在位置 +10 秒 |
| 5 | ⏭ 次へ | ひとつ後へ。リピート「全曲」時は末尾→先頭へ循環 |
| 6 | `2x Hold` | **押している間だけ 2.0x 再生**。離すと設定速度に戻る（一時停止中に押した場合は離すと一時停止に戻る）。**倍速設定ボタンの左側** |
| 7 | 倍速設定 `x1.0` | メニューで `x1.0` / `x1.25` / `x1.5` / `x2.0` を選択。**`2x Hold` の右側** |
| 8 | リピート | 1 ボタンのみ。タップで OFF → 1ファイル → フォルダ内全曲 → OFF と循環 |
| 9 | 画面回転 | 端末の回転ロックに関わらず縦/横を強制切替。長押しメニューで「自動回転に戻す」 |
| 10 | PiP | `AVPictureInPictureController` で開始/終了（動画再生時のみ有効） |
| 11 | 全画面 | **コントロールバー最右端**。全画面表示の開始/終了 |

- 配置順（左→右）: `[⏮][⏪10][▶︎/⏸][⏩10][⏭]  [2x Hold][x1.0][🔁][⟳回転][PiP] … [⛶全画面]`
- 幅が狭い場合（iPhone 縦など）は 2 段構成（上段: 再生系 5 ボタン、下段: その他。全画面は下段最右端）。
- コントロール上部にシークバー（経過/総時間）と現在のファイル名を表示。

### 6.2 リピート時の終了動作

| モード | 再生終了時 |
| --- | --- |
| OFF | 停止（自動で次へ進まない） |
| 1ファイル | 先頭に戻って再生を継続 |
| フォルダ内全曲 | 次の動画/音声へ進み、末尾の次は先頭へ循環（画像はスキップ） |

### 6.3 画面回転

- `UIWindowScene.requestGeometryUpdate(.iOS(interfaceOrientations:))` と `AppDelegate.application(_:supportedInterfaceOrientationsFor:)` で強制。
- iPad で確実に回転させるため `UIRequiresFullScreen = true`（`Config/DrivePlay-Info.plist`）とする。
  - 注意: iPadOS 26 以降のウインドウシステムでは `UIRequiresFullScreen` は非推奨であり、iPad での強制回転が意図通り動作しない可能性がある（実機で要確認・未検証）。

## 7. ジェスチャー

| 操作 | 仕様 |
| --- | --- |
| ピンチイン/アウト | メディアを 1.0〜6.0 倍で拡大縮小。**倍率バッジは表示しない**。1.0 倍付近まで縮小すると位置をリセット |
| ドラッグ（拡大中のみ） | **X 軸（左右）のみ移動**。**Y 軸（上下）は完全固定**。移動量は拡大後の余白範囲内にクランプ |
| メディア切替時 | 倍率と位置をリセット |
| タップ（全画面中） | 解除オーバーレイを 3 秒表示 |

## 8. バックグラウンド再生

- `AVAudioSession` カテゴリ `.playback`（モード `.moviePlayback`）。
- `Config/DrivePlay-Info.plist` の `UIBackgroundModes` に `audio`（Xcode の Signing & Capabilities → Background Modes「Audio, AirPlay, and Picture in Picture」と同等。リポジトリ側で設定済みのため Mac 側での追加は不要だが、Xcode 上での表示確認を推奨）。
- 動画再生中にバックグラウンドへ移行した場合、PiP が開始されていなければ `AVPlayerLayer` から `AVPlayer` を一時的に切り離して音声再生を継続し、フォアグラウンド復帰時に再接続する。
- インライン再生中にホームへ戻ると PiP を自動開始（`canStartPictureInPictureAutomaticallyFromInline = true`）。
- ロック画面/コントロールセンター: タイトル・経過時間・総時間・再生速度を表示し、再生・一時停止・前/次・10 秒戻し/送り・シークに対応。
- 電話等の割り込み終了時、システムが再開を指示した場合は再生を再開。
- AirPlay（外部再生）を許可。

## 9. バージョン管理

- 正: `package.json` の `version`（初期 `1.0.0`、初回プッシュで `1.0.1`）。
- `npm run version:bump`: パッチを +1（`1.0.9` → `1.0.10`、繰り上げなし）し、以下を同期:
  - `Config/Version.xcconfig` の `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`（+1）
  - `Drive Play.xcodeproj/project.xcproj` のターゲット設定 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`（ターゲット設定は xcconfig より優先されるため、こちらが実際にアプリへ反映される）
- 3 か所のいずれかが不一致の場合はエラー終了（自動修正しない）。Xcode 上で Version / Build を手動変更しないこと。
- `npm run version:check`: 整合性確認のみ。
- **GitHub へのプッシュ前に必ず実行**。

## 10. セキュリティ

- OAuth クライアント ID は `Config/Secrets.xcconfig`（Git 管理外）に記述し、ビルド設定経由で Info.plist へ注入（3.1 参照）。Bundle ID（`com.lldkinn9.Drive-Play`）と Team は Xcode プロジェクトのターゲット設定が正。
- OAuth のリダイレクトは `ASWebAuthenticationSession` がカスタムスキームを直接受け取るため、Info.plist への URL スキーム（`CFBundleURLTypes`）登録は不要。
- iOS タイプの OAuth クライアントはクライアントシークレットを使用しない。
- トークンはログ出力しない。リフレッシュトークンは Keychain のみ。
- Drive スコープは `drive.readonly` のみ。ユーザーが同意画面で権限を外した場合はエラーとして明示。

## 11. 既知の制約・未検証事項

- Windows 環境では Swift のコンパイル・実行ができないため、**全 Swift コードは Mac でのビルド・実機確認まで未検証**。
- `project.xcproj`（新形式）に対する Windows 側の編集（`INFOPLIST_FILE` 追加・バージョン値更新）が Xcode で正しく読み込まれるかは未検証。
- `AVURLAssetHTTPHeaderFieldsKey` は非公開ドキュメントのキー。将来の iOS で動作しなくなった場合は `AVAssetResourceLoaderDelegate` 方式への切替を検討する。
- 共有ドライブはファイル検索・フォルダ内一覧で取得可能な範囲のみ対応（共有ドライブ一覧画面はフェーズ1対象外）。
- 大容量画像は全体をメモリに読み込む（ダウンサンプリング未実装）。

## 12. 今後のフェーズ（候補）

- 再生位置の記憶（レジューム）
- サムネイル表示
- 共有ドライブ一覧
- 字幕（SRT）対応の要否検討
