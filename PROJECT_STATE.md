# PROJECT_STATE — Drive Play

> 本ファイルはプロンプト実行のたびに更新する（GEMINI.md 第5章）。日時は日本時間（Asia/Tokyo）。

## 現在の状態

| 項目 | 値 |
| --- | --- |
| アプリバージョン | 1.0.1（build 2） |
| フェーズ | フェーズ1: 基盤構築 → 既存 Xcode プロジェクトへ統合・GitHub プッシュ済み（**Mac でのビルド未検証**） |
| 最終更新 | 2026-12-06 22:00 JST |
| 作業パス（Windows） | `C:\dev\Drive-Play` |
| GitHub | `https://github.com/lldkinn9/Drive-Play.git`（`main`） |
| Xcode | `Drive Play.xcodeproj` / ターゲット `Drive Play` / iOS 27.2+ |
| Bundle ID | `com.lldkinn9.Drive-Play` |
| Google ドライブ側 | `G:\マイドライブ\アプリ開発\iOS APP\Drive Play`（ドキュメント・Secrets バックアップ共有用、`.git` なし） |
| 外部ライブラリ | なし |

## 現在の仕様（要約）

詳細は [docs/SPECIFICATION.md](docs/SPECIFICATION.md)。

- Google Drive API v3（OAuth 2.0 + PKCE、`drive.readonly`、リフレッシュトークンは Keychain）
- フォルダ階層参照・共有アイテム・ファイル名検索・ストリーミング再生（`Authorization: Bearer` 付き `AVURLAsset`）
- 対応形式: 動画 mp4/mov/m4v、音声 mp3/m4a/wav/aac、画像 jpg(jpeg)/png/heic/webp
- 横画面: 左 30% ファイル一覧 / 右 70% メディア + フローティングコントロール（重ねない）
- 縦画面: ヘッダー → メディア → 最下部コントロールパネル（重ねない）
- コントロール: 再生/一時停止、前/次、±10 秒、2x Hold（倍速設定の左）、倍速 x1.0/1.25/1.5/2.0、リピート（OFF/1/全曲）、画面回転、PiP、全画面（最右端）
- ピンチズーム（バッジなし）、拡大中は X 軸のみドラッグ（Y 軸固定）
- バックグラウンド再生・ロック画面コントロール・PiP 自動開始

## 機能チェックリスト（欠落確認用）

### 基盤
- [x] GEMINI.md / PROJECT_STATE.md / docs/SPECIFICATION.md / README.md
- [x] package.json + scripts/bump-version.js（package.json ⇔ Version.xcconfig ⇔ project.xcproj の 3 か所同期、BOM 対応、不一致時エラー）
- [x] 既存 `Drive Play.xcodeproj` 流用（フォルダ同期参照により Swift ファイルは自動登録）
- [x] `Config/App.xcconfig` / `Version.xcconfig` / `DrivePlay-Info.plist` / `Secrets.example.xcconfig`
- [x] `.gitignore`（`Config/Secrets.xcconfig`、`xcuserdata/` 等を除外）
- [x] アプリアイコン（1024px、RGB）+ AccentColor
- [x] GitHub `main` へプッシュ（1.0.1）
- [ ] Mac で xcconfig 割り当て・`Secrets.xcconfig` 配置（ユーザー作業）
- [ ] Mac でビルド成功確認（ユーザー作業）
- [ ] Google ドライブ側に残っているフェーズ1初版ファイル（`project.yml`、`DrivePlay/` 等）の扱いの決定（削除はユーザー承認後）

### アプリ機能（コード実装済み・実機未検証）
- [x] ヘッダー右端バージョン表示
- [x] Google OAuth サインイン / サインアウト（確認ダイアログ + revoke）
- [x] クライアント ID 未設定時の明示表示
- [x] フォルダ階層・共有アイテム・検索
- [x] 動画/音声ストリーミング、トークン失効時の自動再接続（1 回）
- [x] 画像表示
- [x] 横/縦/全画面レイアウト
- [x] 全コントロールボタン
- [x] ピンチズーム・X 軸のみパン
- [x] バックグラウンド再生・ロック画面・割り込み復帰
- [x] PiP

### 実機検証待ち（Mac / 実機）
- [ ] `project.xcproj` の Windows 側編集（`INFOPLIST_FILE` 追加・バージョン値）を Xcode が正しく読み込むか
- [ ] Xcode ビルドエラーの有無（MainActor 既定分離・Member Import Visibility 下での警告/エラー）
- [ ] Google サインイン（本番モード）
- [ ] `AVURLAssetHTTPHeaderFieldsKey` による Bearer ストリーミング
- [ ] 画面ロック時のバックグラウンド再生
- [ ] PiP 開始/終了
- [ ] 回転ロック中の強制回転（iPhone / iPad。iPadOS 26+ では `UIRequiresFullScreen` 非推奨のため要確認）
- [ ] 2x Hold の押下/解放

## 残タスク・未解決事項

- Mac 側での初回ビルド結果の確認（エラーが出たらログを共有してください）
- 次フェーズ候補: 再生位置の記憶、サムネイル、共有ドライブ一覧

## 更新履歴

| 日時（JST） | バージョン | 内容 |
| --- | --- | --- |
| 2026-12-06 22:00 | 1.0.1 | `C:\dev\Drive-Play` に GitHub リポジトリをクローンし、フェーズ1成果物を Mac 作成の `Drive Play.xcodeproj` 構成へ統合。XcodeGen を廃止し、フォルダ同期参照で Swift を自動登録。`project.xcproj` に `INFOPLIST_FILE=Config/DrivePlay-Info.plist` を追加、`MARKETING_VERSION` を `1.0`→`1.0.0` に整合後 bump。プロジェクトの Swift 設定（MainActor 既定分離等）に合わせ `nonisolated`・明示 import・新 `ASWebAuthenticationSession` API に修正。bump スクリプトを 3 か所同期に拡張。GitHub `main` へプッシュ。 |
| 2026-12-06 15:35 | 1.0.0 | フェーズ1: プロジェクト基盤（ルール・仕様・バージョン機構・XcodeGen・アイコン）と SwiftUI アプリ一式を新規作成（Google ドライブ同期フォルダ上）。 |
