# Drive Play

Google ドライブ内の動画・音声・画像を快適に再生する、個人専用の iOS / iPadOS アプリ（SwiftUI + AVFoundation）。

- ルール: [GEMINI.md](GEMINI.md)（必読）
- 現状・進捗: [PROJECT_STATE.md](PROJECT_STATE.md)
- 仕様: [docs/SPECIFICATION.md](docs/SPECIFICATION.md)

| 項目 | 値 |
| --- | --- |
| GitHub | https://github.com/lldkinn9/Drive-Play.git（`main`） |
| Windows 作業パス | `C:\dev\Drive-Play` |
| Xcode | `Drive Play.xcodeproj` / ターゲット `Drive Play` / iOS 27.2+ |
| Bundle ID | `com.lldkinn9.Drive-Play` |

---

## 1. GCP（Google Cloud コンソール）での初期設定 — 無料枠のみ

> 課金アカウントの紐付けは不要です。課金を求められた場合は作業を止めてください。

1. https://console.cloud.google.com/ でプロジェクトを作成。
2. 「API とサービス」→「ライブラリ」→ **Google Drive API** を有効化。
3. OAuth 同意画面（Google Auth Platform）
   - User Type: **外部** / スコープ: `https://www.googleapis.com/auth/drive.readonly`
   - テストユーザーに自分の Google アカウントを追加
   - **公開ステータスを「本番環境（In production）」に変更**（「テスト」のままだとリフレッシュトークンが 7 日で失効）
   - 審査は申請しない。サインイン時の「Google で確認されていません」は「詳細」→「Drive Play（安全ではないページ）に移動」で続行。
4. 「認証情報」→「OAuth クライアント ID」→ 種類 **iOS**、バンドル ID `com.lldkinn9.Drive-Play` → 発行された **クライアント ID** を控える（シークレットはありません）。

## 2. Mac 側での反映手順

```bash
cd <Mac の Drive-Play リポジトリ>
git pull origin main
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
open -e Config/Secrets.xcconfig     # GOOGLE_CLIENT_ID = <クライアントID> を記入して保存
open "Drive Play.xcodeproj"
```

Xcode での初回のみの設定:

1. **Config フォルダをプロジェクトに追加**（参照のみ）: Project Navigator にリポジトリ直下の `Config` フォルダをドラッグ → **Target Membership のチェックは外す**（ビルド対象・リソースに含めない）。
2. **xcconfig の割り当て**: プロジェクト「Drive Play」→ Info タブ → Configurations → Debug / Release の各行で、ターゲット **Drive Play** に `App` を選択。
3. **Build Settings 確認**（ターゲット Drive Play、All 表示）:
   - `Info.plist File` = `Config/DrivePlay-Info.plist`（リポジトリ側で設定済み。空なら入力）
   - `Generate Info.plist File` = Yes のまま
   - `Marketing Version` / `Current Project Version` は手動で変更しない（`npm run version:bump` が管理）
4. **Signing & Capabilities**: Team が `Daiki Yoshino` であることを確認。Background Modes の「Audio, AirPlay, and Picture in Picture」が表示されていなければ **+ Capability → Background Modes** で該当項目にチェック（`UIBackgroundModes=audio` は Info.plist に記述済み）。
5. URL スキーム（URL Types）の登録は **不要**（`ASWebAuthenticationSession` がリダイレクトを直接受け取るため）。
6. 実機を選択して ▶︎ Run。

## 3. Windows（Antigravity）側からのプッシュ手順

```powershell
cd C:\dev\Drive-Play
npm run version:bump   # 必ずコミット前（package.json / Config/Version.xcconfig / project.xcproj を同期）
git add -A
git commit -m "変更内容"
git push origin main
```

## 4. ユーザーが設定すべき項目（ダミー値は入れていません）

| 項目 | 設定場所 | 未設定時の挙動 |
| --- | --- | --- |
| OAuth クライアント ID | `Config/Secrets.xcconfig` → `GOOGLE_CLIENT_ID` | アプリ内に「クライアント ID が未設定」と表示し、サインイン不可 |
| xcconfig の割り当て | Xcode → Project → Info → Configurations | クライアント ID が注入されず「未設定」表示 |
| OAuth 同意画面の公開ステータス | GCP コンソール | 「テスト」のままだと 7 日ごとに再ログインが必要 |
