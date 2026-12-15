# GQuota macOS 版本號與發佈流程

## 版本號規則（SemVer）

- **Tag 格式**：`vMAJOR.MINOR.PATCH`（例如 `v1.0.1`），預發佈版本可使用 `v1.0.1-beta.1`。
  - `MAJOR`：重大架構或不相容變更
  - `MINOR`：新增功能或重大 UI 改版
  - `PATCH`：Bug 修復、細節調整
- **App 版本對應**：
  - `CFBundleShortVersionString`（`MARKETING_VERSION`）：自動取自 Tag 的 `MAJOR.MINOR.PATCH`（去掉 `v` 前綴與預發佈後綴）。
  - `CFBundleVersion`（`CURRENT_PROJECT_VERSION`）：自動從 `gh-pages` 分支 `appcast.xml` 既有的最大 `sparkle:version` 加 1 遞增（例如 `6` → `7` → `8`），並與 `Config/Base.xcconfig` 取較大值，維持精簡整數且不受壓縮 commit 歷史影響。

## 建置 Target 說明

- **`GQuotaMac`（Sideload 主力版）**：使用 `Config/Sideload.xcconfig` 與 `Apps/GQuotaMac/GQuotaMac.Sideload.entitlements`，連結 Sparkle 2 並啟用 `ENABLE_SPARKLE` 自動更新功能。
- **`GQuotaMacAppStore`（預留上架版）**：使用 `Config/AppStore.xcconfig` 與 `Apps/GQuotaMac/GQuotaMac.AppStore.entitlements`，不含 `Sparkle.framework`、無 `SU*` Info.plist 鍵與 Sparkle `temporary-exception`。

## Sparkle 2 自動更新與 GitHub Pages 設定

1. **GitHub Pages**：在 GitHub Repository 設定中啟用 GitHub Pages，來源設為 `gh-pages` 分支 `/ (root)`，對外提供 `https://raymao96.github.io/GQuota/appcast.xml`。
2. **EdDSA 金鑰管理**：
   - 公鑰 (`SUPublicEDKey`) 已透過 `Config/Sideload.xcconfig` 的 `SPARKLE_PUBLIC_ED_KEY` 寫入 `GQuotaMac` Target 的 `Info.plist`。
   - 私鑰請透過 Sparkle 官方工具 `generate_keys` 產生後，存入 GitHub Repository Secrets：`SPARKLE_EDDSA_PRIVATE_KEY`（**嚴禁寫入程式碼或 git 歷史**）。
   - 若尚未設定 `SPARKLE_EDDSA_PRIVATE_KEY`，CI 會在發佈流程優雅跳過 `appcast.xml` 簽署與 `gh-pages` 推送（僅產出 `.dmg` 與 `.zip` 供手動測試）。
3. **預發佈（Prerelease）行為**：當 Release 勾選 Prerelease、`workflow_dispatch` 勾選 `prerelease` 或 Tag 含有 `-` 預發佈後綴（如 `-beta`、`-rc`）時，CI 會自動跳過更新正式 `appcast.xml` 與 `gh-pages` 推送，避免測試版推送給正式版使用者。

## 發佈方式

### 方式一：從 GitHub Releases 頁面發佈（推薦）
1. 前往 GitHub Repository 的 **Releases** → **Draft a new release**。
2. 在 **Choose a tag** 輸入新版本號（例如 `v1.0.1`）並選擇 **Create new tag on publish**。
3. 填寫標題與（可選）更新說明後點擊 **Publish release**。
4. GitHub Actions（`.github/workflows/release-mac.yml`）會自動：
   - 執行 `GQuotaCore` 單元測試
   - 編譯 Universal (`arm64` + `x86_64`) `GQuota.app`（`GQuotaMac` Target / `Sideload` 組態）並由內而外簽章（含 `Sparkle.framework` 內的 XPC Services、`Updater.app`、`Autoupdate` 與 `GQuotaMacWidget.appex`）後以 `codesign --verify --deep --strict` 驗章
   - 使用 `scripts/dmg-settings.py` 與 `scripts/dmg-background.png` 打包 `GQuota-<tag>-macOS.dmg`（附 `.sha256`）供首次安裝
   - 使用 `ditto -c -k --sequesterRsrc --keepParent` 打包 `GQuota-<tag>-macOS.zip` 供 Sparkle 2 軟體內更新使用
   - 若 Release 內容為空則自動產生變更日誌，並附加安裝說明與 SHA-256 校驗碼
   - 將 `.dmg`、`.dmg.sha256` 與 `.zip` 一併上傳至該 Release
   - 下載 Sparkle release tools 的 `sign_update`，以 `SPARKLE_EDDSA_PRIVATE_KEY` 簽署 `.zip`，保留既有歷史 `<item>` 條目並更新 `gh-pages` 分支的 `appcast.xml`（僅針對正式版 Release；預發佈版本會自動跳過）

### 方式二：從 Actions 頁面手動觸發
1. 前往 **Actions** → **Release macOS DMG** → **Run workflow**。
2. 輸入版本號（例如 `v1.0.1`），Workflow 會自動建立對應 Git Tag、產生 Release Notes、建立 Release、上傳 `.dmg`／`.sha256`／`.zip` 並更新 `gh-pages` 的 `appcast.xml`。
