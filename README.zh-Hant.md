<div align="center">

<img src="docs/icons/GQuota-AppIcon-iOS-1024.png" alt="GQuota Icon" width="96" height="96" />

# GQuota

**原生 macOS 選單列與深度版 Dashboard 工具，即時追蹤 Gemini 與 Antigravity 的 5 小時／每週額度、本機 Token 用量、API 換算金額與訂閱回本分析 — 本機優先、唯讀、重視隱私。**

[![Release](https://img.shields.io/github/v/release/raymao96/GQuota?style=flat-square&color=4f6ef7)](https://github.com/raymao96/GQuota/releases)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Universal)-black?style=flat-square&logo=apple)](https://github.com/raymao96/GQuota/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](project.yml)
[![License](https://img.shields.io/badge/License-AGPL--3.0-10b981?style=flat-square)](LICENSE)

[English](README.md) · **繁體中文**

[核心功能](#核心功能) · [介面預覽](#介面預覽) · [安裝方式](#安裝方式) · [隱私與安全](#隱私與安全) · [從原始碼建置](#從原始碼建置)

</div>

## 核心功能

- **即時額度與重置追蹤**：同時掌握 **Gemini** 與 **Antigravity** 的 5 小時（`5H`）與每週（`WEEK`）額度，提供重置倒數、每週消耗節奏曲線與重置時間軸。
- **深度版主視窗 Dashboard**：按下 `⌘D` 或從選單列／Dock 開啟完整桌面主視窗，包含 **即時概況**、**額度與重置**，以及 **5 大深度分析頁面**：**依工作階段**、**依模型**、**依專案**、**依日期（用量熱力圖）** 與 **依月份**。
- **本機 Token 增量解析與訂閱回本分析**：經使用者授權後以唯讀方式增量解析本機 Antigravity 用量紀錄（**免登入 Google 也能以純本機模式使用**），自動換算 API 金額（USD）、偵測訂閱方案並繪製滾動區間的訂閱成本效益與回本曲線。
- **選單列＋Dock 雙棲與 7 款自訂圖示**：提供輕量選單列 Spark Ring 狀態環（支援 **圓環 / 進度條** 彈窗樣式、**剩餘 / 已用** 顯示模式與 **淺色 / 深色 / 跟隨系統** 主題），並支援 **保留在 Dock 上**、原生 **登入時啟動**，以及 **7 款自訂 Dock 圖示** 即時切換。
- **Sparkle 2 自動更新與三語系介面**：內建 Sparkle 2 軟體內自動更新與 English、繁體中文、简体中文三語系，提供原生 Universal 二進位檔（`arm64` + `x86_64`），相容 macOS 14.0 Sonoma 以上版本。

## 介面預覽

### 深度版 Dashboard 主視窗

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_overview_light_zh_hant.webp" alt="深度版 Dashboard - 即時概況（淺色）" width="460" /><br />
      <sub><b>即時概況（淺色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_overview_breakeven_light_zh_hant.webp" alt="深度版 Dashboard - 訂閱成本效益與回本分析" width="460" /><br />
      <sub><b>訂閱成本效益與回本分析</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_quotas_resets_light_zh_hant.webp" alt="深度版 Dashboard - 額度與重置" width="460" /><br />
      <sub><b>額度與重置（消耗曲線與重置紀錄）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_sessions_light_zh_hant.webp" alt="深度版 Dashboard - 依工作階段" width="460" /><br />
      <sub><b>依工作階段（工作內容摘要與呼叫明細）</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_models_light_en.webp" alt="深度版 Dashboard - 依模型" width="460" /><br />
      <sub><b>依模型（Token 與 API 金額分布）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_projects_light_zh_hans.webp" alt="深度版 Dashboard - 依專案" width="460" /><br />
      <sub><b>依專案</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_daily_heatmap_dark_zh_hant.webp" alt="深度版 Dashboard - 依日期熱力圖（深色）" width="460" /><br />
      <sub><b>依日期 — 用量熱力圖（深色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_monthly_dark_zh_hant.webp" alt="深度版 Dashboard - 依月份（深色）" width="460" /><br />
      <sub><b>依月份（全年 12 個月統計）</b></sub>
    </td>
  </tr>
</table>

### 選單列彈窗

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_rings_dark_zh_hant.webp" alt="選單列彈窗 - 圓環樣式（深色）" width="340" /><br />
      <sub><b>選單列彈窗 — 圓環樣式（深色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_bars_light_zh_hant.webp" alt="選單列彈窗 - 進度條樣式（淺色）" width="340" /><br />
      <sub><b>選單列彈窗 — 進度條樣式（淺色）</b></sub>
    </td>
  </tr>
</table>

## 安裝方式

1. 前往 [GitHub Releases](https://github.com/raymao96/GQuota/releases) 下載最新版本的 `GQuota-v*-macOS.dmg`。
2. 開啟 `.dmg` 後，將 **GQuota.app** 拖曳至 **應用程式（Applications）** 資料夾。
3. 啟動 **GQuota**（安裝後預設開啟「保留在 Dock 上」，會自動顯示深度版 Dashboard 並同時常駐於 Dock 與選單列；也可於設定關閉改為純選單列模式，隨時按 `⌘D` 開啟 Dashboard；後續版本可直接透過內建 Sparkle 2 自動更新）。

### 首次開啟說明（macOS Gatekeeper 警告）

由於 GQuota 目前採開源免費發佈，使用本機 ad-hoc 簽章（尚未經過付費 Apple Developer ID 公證），第一次從網路下載並開啟時，macOS 會跳出*「無法驗證開發者」*或*「GQuota 已損毀，無法打開」*的系統警告。檔案本身沒有損毀，只需透過以下**任一方式**放行一次即可：

- **方式一：終端機解除隔離標籤（推薦）**
  ```bash
  xattr -cr /Applications/GQuota.app
  ```
  執行後直接重新點開 **GQuota** 即可正常使用。
- **方式二：從系統設定放行**
  前往 **系統設定 → 隱私權與安全性**，滑到最下方安全性區塊，點擊 GQuota 旁的 **強制打開**。

（選用）你可以使用每次 Release 隨附的 `.sha256` 校驗下載檔案完整性：
```bash
shasum -a 256 -c GQuota-v*-macOS.dmg.sha256
```

## 隱私與安全

- **本機優先、無後端伺服器**：所有額度查詢皆由你的 Mac 直接連線至 Google 官方端點（也支援完全不登入的 **純本機模式**），不經任何第三方中繼伺服器，也沒有任何遙測或追蹤碼。
- **純唯讀與脫敏診斷**：額度查詢與本機 Token 解析均為唯讀操作；匯出診斷報告時會自動移除 Cookie、憑證、Email、對話內容與使用者真實本機路徑。
- **乾淨的 App Sandbox**：於 macOS 沙盒環境中執行並移除 App Group 以消除多餘 TCC 權限彈窗；讀取本機目錄需由使用者透過 macOS Security-Scoped Bookmarks 明確授權。
- **公開透明建置**：所有 Release 皆由 [GitHub Actions](.github/workflows/release-mac.yml) 公開自動跑測試、編譯並打包。

## 從原始碼建置

**環境需求**：macOS 14.0+、Xcode 16+（Swift 6）與 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```bash
# 1. 產生 Xcode 專案
brew install xcodegen
xcodegen generate

# 2. 執行核心單元測試
swift test --package-path Packages/GQuotaCore

# 3. 以 Xcode 開啟並執行 GQuotaMac scheme
open GQuota.xcodeproj
```

版本號規範與自動發佈流程請參閱 [docs/RELEASE.md](docs/RELEASE.md)。

## 授權條款

本專案採用 [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) 開源授權。
