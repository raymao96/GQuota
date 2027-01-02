# GQuota Agent 開發規範（AGENTS.md）

本文件定義 GQuota 專案的架構邊界、建置指令、UI 文案規則與隱私紅線。所有開發與審查 Agent 在修改程式碼前皆須遵守。

## 1. 專案結構與單一真實來源
- `project.yml`：XcodeGen 專案定義的唯一真實來源。凡新增／移除檔案、修改 `Info.plist`、`entitlements`、URL Scheme 或相依套件，必須修改 `project.yml` 後執行 `xcodegen generate`，禁止僅手動修改 `.xcodeproj`。
- `Apps/GQuotaMac/`：macOS 主程式（選單列常駐 + 深度 Dashboard 視窗 + 設定頁 + 本機 Google Web Session 登入）。
- `Apps/GQuotaMacTests/`：macOS 主程式單元測試。
- `Packages/GQuotaCore/Sources/GQuotaCore/`：共用資料模型、配額解析、本機 Token 掃描、歷史持久化（`UsageHistoryStore`）、脫敏診斷（`DiagnosticsExporter`）與多語系（`GQuotaL10n`）。
- `Packages/GQuotaCore/Sources/GQuotaUI/`：共用 SwiftUI 介面元件（選單列彈窗、環形／橫條進度視圖、Dashboard 視圖）。

## 2. 建置與測試必跑指令
每次完成修改後，必須驗證以下三項皆通過且零錯誤：
1. 重新產生專案檔（如有異動結構或設定）：
   `xcodegen generate`
2. 核心套件單元測試：
   `swift test --package-path Packages/GQuotaCore`
3. 雙 Target 建置與 App 測試：
   - `GQuotaMac`（Sideload，含 Sparkle 2）編譯通過且 `GQuotaMacTests` 全數通過。
   - `GQuotaMacAppStore`（Release，無 Sparkle 2）編譯通過。

## 3. 架構與沙盒紅線
- **雙發行通道隔離**：
  - `Sparkle` 僅限 `GQuotaMac`（Sideload）Target 使用，禁止洩漏至 `GQuotaMacAppStore`（App Store 版本須能乾淨編譯且不含 Sparkle 權限）。
  - 兩組 Target 皆啟用 App Sandbox，所有檔案存取權限必須透過 Security-Scoped Bookmarks 取得並寫明於對應 `.entitlements`。
- **主執行緒與歷史資料效能**：
  - 讀取與聚合本機歷史資料一律透過單次讀取＋記憶體快取 API（如 `UsageHistoryStore.dashboardAnalyticsSnapshot`），禁止在主執行緒或切換時間區間時重複全量讀檔與 JSON 反序列化。
  - 跨日／跨時區增量快取不可將依賴 `referenceDate` 的統計結果直接快取於檔案指紋下，須依當下時間與時區動態重算。

## 4. 視窗與常駐生命週期（選單列 + 深度 App 雙棲）
- `Info.plist` 與 `Info.AppStore.plist` 維持 `LSUIElement = true` 起步，由執行期依使用者的「保留在 Dock 上」（`showInDock`）偏好動態切換 `NSApp.setActivationPolicy(.regular)` 或 `.accessory`。
- **開啟「保留在 Dock 上」**：常駐於 Dock 與 `⌘Tab`；啟動 App 與點擊 Dock 圖示（`applicationShouldHandleReopen(_:hasVisibleWindows:)`）時應開啟或聚焦 Dashboard 主視窗。
- **關閉「保留在 Dock 上」**：維持 `.accessory` 不佔用 Dock，啟動時僅駐留選單列，透過選單列彈窗右上角動作按鈕或 `⌘D` 開啟主視窗。
- **關窗不退出**：關閉 Dashboard 主視窗（`windowShouldClose`）一律隱藏（`orderOut(nil)`）而非結束程序，確保選單列與背景輪詢不受影響。

## 5. UI、多語系與預覽圖規範
- **全面走 `GQuotaL10n`**：所有使用者可見文案（含按鈕、單位、Tooltip、無障礙標籤、Alert）皆必須使用 `GQuotaL10n`，並同步維護 `en`、`zh-Hant`、`zh-Hans` 三語系，**禁止**在 View 中硬編碼可見字串。
- **繁體中文文案禁用詞**：禁止出現「池／雙池」、「歷史 xx」、破折號拼接標題、以及帶空白斜線的選單名稱。
- **預覽圖分流與輕量化**：凡修改 `MenuBarPopoverContentView` 或 Dashboard 相關畫面，應更新 `Packages/GQuotaCore/Tests/GQuotaCoreTests/PreviewRendererTests.swift`（傳入與實機一致的互動回呼如 `onOpenDashboard`），其產出的開發驗證截圖預設寫入已忽略的 `.build/previews/`，**禁止**將開發驗證用 PNG 提交進 Git。`docs/previews/` 僅保留 `README.md` 與 `README.zh-Hant.md` 實際引用的展示圖（採 `.webp` 格式），僅於需要更新文件展示圖時再轉換更新。

## 6. 隱私與安全紅線
- Google Web Session Cookies 僅能儲存在本機，嚴禁上傳至任何遠端端點或寫入一般日誌。
- 診斷匯出（純文字與 JSON）皆須經 `DiagnosticsExporter` 完整脫敏，且兩者欄位保持對齊，**嚴禁**洩漏憑證、Cookie、Email、對話原文或使用者真實本機路徑。
