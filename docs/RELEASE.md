# GQuota macOS 版本號與發佈流程

## 版本號規則（SemVer）

- **Tag 格式**：`vMAJOR.MINOR.PATCH`（例如 `v1.0.1`），預發佈版本可使用 `v1.0.1-beta.1`。
  - `MAJOR`：重大架構或不相容變更
  - `MINOR`：新增功能或重大 UI 改版
  - `PATCH`：Bug 修復、細節調整
- **App 版本對應**：
  - `CFBundleShortVersionString`（`MARKETING_VERSION`）：自動取自 Tag 的 `MAJOR.MINOR.PATCH`（去掉 `v` 前綴與預發佈後綴）。
  - `CFBundleVersion`（`CURRENT_PROJECT_VERSION`）：自動取自 `git rev-list --count HEAD`，確保每次建置單調遞增。

## 發佈方式

### 方式一：從 GitHub Releases 頁面發佈（推薦）
1. 前往 GitHub Repository 的 **Releases** → **Draft a new release**。
2. 在 **Choose a tag** 輸入新版本號（例如 `v1.0.1`）並選擇 **Create new tag on publish**。
3. 填寫標題與（可選）更新說明後點擊 **Publish release**。
4. GitHub Actions（`.github/workflows/release-mac.yml`）會自動：
   - 執行 `GQuotaCore` 單元測試
   - 編譯 Universal (`arm64` + `x86_64`) `GQuota.app`（`Sideload` 組態）並簽章驗章
   - 使用 `scripts/dmg-settings.py` 與 `scripts/dmg-background.png` 打包 `GQuota-<tag>-macOS.dmg`
   - 若 Release 內容為空則自動產生變更日誌，並附加安裝說明與 SHA-256 校驗碼
   - 自動將 `.dmg` 與 `.dmg.sha256` 附件上傳至該 Release

### 方式二：從 Actions 頁面手動觸發
1. 前往 **Actions** → **Release macOS DMG** → **Run workflow**。
2. 輸入版本號（例如 `v1.0.1`），Workflow 會自動建立對應 Git Tag、產生 Release Notes、建立 Release 並上傳 `.dmg` 與 `.sha256`。
