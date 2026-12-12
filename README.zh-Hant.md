<div align="center">

<img src="docs/icons/GQuota-AppIcon-iOS-1024.png" alt="GQuota Icon" width="96" height="96" />

# GQuota

**原生 macOS 選單列工具與桌面 Widget，即時追蹤 Gemini 與 Antigravity 的 5 小時與週額度 — 本機優先、唯讀、重視隱私。**

[![Release](https://img.shields.io/github/v/release/raymao96/GQuota?style=flat-square&color=4f6ef7)](https://github.com/raymao96/GQuota/releases)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Universal)-black?style=flat-square&logo=apple)](https://github.com/raymao96/GQuota/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](project.yml)
[![License](https://img.shields.io/badge/License-AGPL--3.0-10b981?style=flat-square)](LICENSE)

[English](README.md) · **繁體中文**

[核心功能](#核心功能) · [介面預覽](#介面預覽) · [安裝方式](#安裝方式) · [隱私與安全](#隱私與安全) · [從原始碼建置](#從原始碼建置)

</div>

## 核心功能

- **雙池額度監控**：同時掌握 **Gemini** 與 **Antigravity** 的 5 小時（`5H`）與每週（`WEEK`）額度，並提供重置倒數與消耗節奏標記。
- **原生選單列與桌面 Widget**：以 SwiftUI / WidgetKit 原生打造，支援選單列 Spark Ring 狀態環（可選擇顯示百分比）與多種尺寸桌面 Widget。
- **彈性視覺風格**：自由切換 **圓環（Rings）** 與 **進度條（Bars）** 樣式、**剩餘 / 已用** 顯示模式，以及 **淺色 / 深色 / 跟隨系統** 主題。
- **選用本機 Token 統計**：經使用者手動授權資料夾後，以唯讀方式顯示 Antigravity 今日與本週本機 Token 用量。
- **多語系介面**：內建 English、繁體中文、简体中文。
- **Universal 原生支援**：支援 macOS 14.0 Sonoma 以上版本，完整相容 Apple Silicon（`arm64`）與 Intel（`x86_64`）。

## 介面預覽

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_rings_dark_zh_hant.png" alt="選單列彈窗 - 圓環（深色）" width="340" /><br />
      <sub><b>選單列彈窗 — 圓環樣式（深色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_bars_light_zh_hant.png" alt="選單列彈窗 - 進度條（淺色）" width="340" /><br />
      <sub><b>選單列彈窗 — 進度條樣式（淺色）</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/style_a_rings_large_dark.png" alt="桌面 Widget - 圓環（深色）" width="340" /><br />
      <sub><b>桌面 Widget — 圓環樣式（深色）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/style_b_bars_widget_dark.png" alt="桌面 Widget - 進度條（深色）" width="340" /><br />
      <sub><b>桌面 Widget — 進度條樣式（深色）</b></sub>
    </td>
  </tr>
</table>

## 安裝方式

1. 前往 [GitHub Releases](https://github.com/raymao96/GQuota/releases) 下載最新版本的 `GQuota-v*-macOS.dmg`。
2. 開啟 `.dmg` 後，將 **GQuota.app** 拖曳至 **應用程式（Applications）** 資料夾。
3. 啟動 **GQuota**（會常駐於上方選單列，不會佔用 Dock）。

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

- **本機優先、無後端伺服器**：所有額度查詢皆由你的 Mac 直接連線至 Google 官方端點，不經任何第三方中繼伺服器，也沒有任何遙測或追蹤碼。
- **純唯讀設計**：額度查詢與選用的本機 Token 解析均為唯讀操作。
- **App Sandbox 保護**：於 macOS 沙盒環境中執行；讀取本機目錄需由使用者透過 macOS Security-Scoped Bookmarks 明確授權。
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
