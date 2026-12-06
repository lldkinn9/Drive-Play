# GEMINI.md — Drive Play 開発ルール（必読・厳守）

本ファイルは、Drive Play プロジェクトで AI エージェント（Antigravity / Gemini 等）および開発者が **常に厳守するルール** を定義する。
すべての作業開始前に本ファイルと `PROJECT_STATE.md` を確認すること。

---

## 0. プロジェクト概要

- iOS / iPadOS ネイティブアプリ（SwiftUI + AVFoundation / AVKit / MediaPlayer）。
- 個人専用アプリ（Apple Developer Program 有料アカウントで自分の実機にのみインストール。一般配布・App Store 公開はしない）。
- 開発フロー: **Windows 11（Antigravity）で `C:\dev\Drive-Play` を編集 → GitHub（`main`）へプッシュ → M2 MacBook で `git pull` → 既存の `Drive Play.xcodeproj` を Xcode で開いて実機ビルド**。
- 応答・ドキュメントはすべて **日本語** で記述する。

| 項目 | 値 |
| --- | --- |
| 作業パス（Windows・Git 作業コピー） | `C:\dev\Drive-Play` |
| GitHub リポジトリ | `https://github.com/lldkinn9/Drive-Play.git`（`main` ブランチ） |
| Xcode プロジェクト | `Drive Play.xcodeproj`（ターゲット `Drive Play`、Mac 側で作成したものを流用） |
| ソースフォルダ | `Drive Play/`（フォルダ同期参照。配下に置いたファイルは自動でターゲットに含まれる） |
| Bundle Identifier | `com.lldkinn9.Drive-Play` |
| Minimum Deployments | iOS 27.2 |
| Google ドライブ側フォルダ | `G:\マイドライブ\アプリ開発\iOS APP\Drive Play`（ドキュメント・`Secrets.xcconfig` バックアップ共有用。**`.git` を置かない**） |

---

## 1. 料金に関するルール（最重要）

- **開発・運用ともに料金を一切発生させない。**
- Google Cloud（Drive API 等）は無料枠の範囲内でのみ利用する。課金アカウントの紐付け、有料 API、有料 SaaS、有料ライブラリは使用しない。
- 有料機能や課金が発生する可能性がある変更・提案は、**実施前に必ずユーザーへ報告し、明示的な承認を得る** こと。
- Apple Developer Program（既に支払い済み）以外の新たな支出を前提とした設計をしない。

## 2. エラー・不整合時のルール

- エラー、ビルド失敗、仕様との不整合、検証できない事項が発生した場合は **勝手に先へ進めず、必ずユーザーへ報告** する。
- **成功したフリ、ダミーデータ・デモデータ・モックによるごまかしは絶対禁止。**
  - 例: 認証情報が未設定なら「未設定」と明示的にエラー表示する。偽のファイル一覧や偽の再生成功表示をしない。
- 根拠（ソース）が確認できない情報は推測で作らず、「わからない」「未検証」と正直に記載する。
- Windows 環境では Swift のコンパイル・実機検証ができないため、**Mac 側でのビルド結果を確認するまでは「未検証」として扱う**。
- プロジェクトの Swift 設定（`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`、Approachable Concurrency、Member Import Visibility）に合わせ、純粋なデータ型・エラー型は `nonisolated` を付け、使用モジュールは各ファイルで明示的に `import` する。

## 3. AI モデル利用ルール

- `gemini-2.x` / `gemini-1.x` 等の **廃止・旧世代モデルは使用禁止**（ブラックリスト扱い。コード・設定・スクリプトのいずれにも記述しない）。
- 将来 Gemini API をアプリ／スクリプトに組み込む場合は、モデル名をハードコードせず環境変数（例: `GEMINI_MODEL`）から解決し、デフォルトはバージョン非固定の公式エイリアスを使用する。
- 現時点（フェーズ1）でアプリは Gemini API を使用していない。

## 4. バージョン管理ルール

- **GitHub へプッシュする前に必ず `npm run version:bump` を実行** し、バージョンを `0.0.1`（パッチ）ずつ増加させる。
  - 初期値: `1.0.0`
  - 同期対象: `package.json` の `version`、`Config/Version.xcconfig` の `MARKETING_VERSION`、`Drive Play.xcodeproj/project.xcproj` のターゲット設定 `MARKETING_VERSION`（同時に `CURRENT_PROJECT_VERSION` も +1）。
  - アプリのヘッダー右端に表示される `vX.Y.Z` は `MARKETING_VERSION`（= `CFBundleShortVersionString`）から自動取得される。
- 3 か所のバージョンが不一致の場合、スクリプトはエラー終了する。**不一致を手作業で黙って修正せず、原因を報告** すること。
  - Mac の Xcode で Version / Build を手動変更しないこと（不一致の原因になる）。
- `npm run version:check` で整合性のみ確認できる。

## 5. PROJECT_STATE.md 更新ルール

- **毎回のプロンプト実行時に必ず `PROJECT_STATE.md` を更新** する（進捗チェックリスト・更新履歴・未解決事項）。
- 更新履歴の日時は日本時間で記録する。

## 6. タイムゾーン

- 日時はすべて **日本時間（`Asia/Tokyo`, JST, UTC+9）** を使用する（ドキュメント、ログ、スクリプト出力）。

## 7. 作業場所と Google ドライブ同期の扱い

- **コード編集・npm スクリプト・Git 操作はすべて `C:\dev\Drive-Play`（ローカルディスク）で行う。**
- Google ドライブ同期フォルダ `G:\マイドライブ\アプリ開発\iOS APP\Drive Play` には **`.git` を置かない**。
  - 用途はドキュメントの共有と `Config/Secrets.xcconfig` のバックアップのみ。同期によるファイルロック競合を避けるため、そこでビルドやスクリプト実行をしない。
  - ローカル検証が必要な場合も、同期フォルダではなく一時コピーまたは `C:\dev\Drive-Play` 上で行う。
- `Drive Play.xcodeproj` は Mac で作成したものを流用する（XcodeGen は使用しない。上書き・破棄しない）。
  - ソースフォルダ `Drive Play/` はフォルダ同期参照のため、Windows 側で Swift ファイルを追加すれば Mac 側の登録作業は不要。
  - `Info.plist` や `.xcconfig` を `Drive Play/` 配下に置かない（リソースとしてコピーされビルドエラーになる）。`Config/` に置く。
  - `project.xcproj` を Windows 側で編集するのは、ビルド設定の最小限の変更と `version:bump` による自動更新のみ。`xcuserdata/` は Git 管理対象外。

## 8. セキュリティとプライバシー

- API キー、OAuth クライアントシークレット、パスワード、トークン等を **ソースコードにハードコードしない**。
  - OAuth クライアント ID は `Config/Secrets.xcconfig`（Git 管理外）に記述し、`Config/App.xcconfig` → ビルド設定 → `Config/DrivePlay-Info.plist` の経路で注入する。
  - テンプレートは `Config/Secrets.example.xcconfig`。バックアップは Google ドライブ側フォルダにのみ置く。
- OAuth リフレッシュトークンは **Keychain**（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）にのみ保存する。UserDefaults やファイルに保存しない。
- アクセストークンをログに出力しない。
- OAuth は PKCE + `state` 検証付きの Authorization Code フローを使用する。
- Drive API のスコープは読み取り専用（`drive.readonly`）に限定する。

## 9. 人間の承認が必須な操作

- 外部へのメール送信、データの削除、金銭・契約に関わる処理は **必ず人間の確認と承認を得る**。
- 取り返しのつかない変更（コードの破壊的修正、一括削除、強制プッシュ、一斉送信など）を自己判断で実行しない。

## 10. 機能の維持・外部連携・自動化（開発前提.txt より）

- 機能開発を進める際は、**以前に構築した機能が欠落していないか随時チェック** する（`PROJECT_STATE.md` の機能チェックリストで確認）。
- 機能重複などで不要と判断できる機能があっても **自己判断で削除せず、必ずユーザーへ確認** してから削除する。
- 外部ツール・外部 API・MCP との連携は積極的に検討してよいが、**料金を発生させないことが前提**。費用的制限がある場合は相談する。
- 自動化可能な部分は、極力 Gemini spark / GAS を用いて環境に依存しない形で実現する。
- DB が必要な場合はまず GAS を利用し、不十分な場合のみ Supabase を検討する（Supabase 利用時は RLS 等でセキュリティを高く保ち、第三者のアクセス・変更を防ぐ）。※フェーズ1では DB は不使用。
- GitHub へのプッシュ（`/dep` コマンドや `git push`）時は、**コミット前に** `npm run version:bump` を実行する（第4章）。
- AI エージェント実行時に、動いたふりをして正常時の表記を出したり、サンプル・ダミーデータを表示することは絶対に禁止。

## 11. 技術方針

- 外部メディアライブラリは導入しない（AVFoundation / AVKit / MediaPlayer のみ）。
- 対応形式は iOS ネイティブで再生・表示できる拡張子のみ:
  - 動画: `mp4` / `mov` / `m4v`
  - 音声: `mp3` / `m4a` / `wav` / `aac`
  - 画像: `jpg`(`jpeg`) / `png` / `heic` / `webp`
- メディア表示領域の上にバッジ・テキスト等を重ねない（全画面解除オーバーレイのみ例外）。
- 縦画面ではメディアとコントロールを絶対に重ねない。
