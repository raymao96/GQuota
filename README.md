<div align="center">

<img src="docs/icons/GQuota-AppIcon-iOS-1024.png" alt="GQuota Icon" width="96" height="96" />

# GQuota

**Native macOS menu bar & deep analytics Dashboard app for tracking Gemini and Antigravity 5H & weekly quotas, local token usage, API-equivalent cost, and subscription ROI — local-first, read-only, and privacy-focused.**

[![Release](https://img.shields.io/github/v/release/raymao96/GQuota?style=flat-square&color=4f6ef7)](https://github.com/raymao96/GQuota/releases)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Universal)-black?style=flat-square&logo=apple)](https://github.com/raymao96/GQuota/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](project.yml)
[![License](https://img.shields.io/badge/License-AGPL--3.0-10b981?style=flat-square)](LICENSE)

**English** · [繁體中文](README.zh-Hant.md)

[Features](#features) · [Screenshots](#screenshots) · [Installation](#installation) · [Privacy](#privacy--security) · [Build from Source](#build-from-source)

</div>

## Features

- **Live Quota & Reset Tracking** — Monitor **Gemini** and **Antigravity** 5-hour (`5H`) and weekly (`WEEK`) quotas side by side with reset countdowns, burn-down pacing, and weekly reset timelines.
- **Deep Analytics Dashboard** — Open the full desktop Dashboard (`⌘D` or from the menu bar / Dock) featuring **Live Overview**, **Quotas & Resets**, and **5 deep analytics views**: **By Session**, **By Model**, **By Project**, **By Day** (activity heatmap), and **By Month**.
- **Local Token Parsing & Subscription ROI** — Incrementally parses authorized local Antigravity usage logs (works in **Local-Only Mode** even without signing in to Google), calculates API-equivalent USD costs, auto-detects subscription tiers, and visualizes break-even & ROI.
- **Menu Bar + Dock Dual Mode & 7 Custom Dock Icons** — Lightweight SwiftUI menu bar Spark Ring (with **Rings / Bars** popover styles, **Remaining / Used** modes, and **Light / Dark / System** themes), **Keep in Dock** (enabled by default), native **Launch at Login**, and **7 customizable Dock icons** with instant switching.
- **Sparkle 2 Auto-Updates & Multilingual UI** — Built-in in-app updates via Sparkle 2, English / 繁體中文 / 简体中文 support, and native Universal binary (`arm64` + `x86_64`) for macOS 14.0 Sonoma and later.

## Screenshots

### Deep Analytics Dashboard

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_overview_light_zh_hant.webp" alt="Dashboard - Live Overview (Light)" width="460" /><br />
      <sub><b>Live Overview (Light)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_overview_breakeven_light_zh_hant.webp" alt="Dashboard - Subscription Break-Even & ROI" width="460" /><br />
      <sub><b>Subscription Break-Even &amp; Cost ROI</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_quotas_resets_light_zh_hant.webp" alt="Dashboard - Quotas & Resets" width="460" /><br />
      <sub><b>Quotas &amp; Resets</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_sessions_light_zh_hant.webp" alt="Dashboard - By Session" width="460" /><br />
      <sub><b>By Session (Work Summary &amp; Call Timeline)</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_models_light_en.webp" alt="Dashboard - By Model" width="460" /><br />
      <sub><b>By Model (Token &amp; API Cost Breakdown)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_projects_light_zh_hans.webp" alt="Dashboard - By Project" width="460" /><br />
      <sub><b>By Project</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_daily_heatmap_dark_zh_hant.webp" alt="Dashboard - By Day Heatmap (Dark)" width="460" /><br />
      <sub><b>By Day — Usage Heatmap (Dark)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/dashboard_monthly_dark_zh_hant.webp" alt="Dashboard - By Month (Dark)" width="460" /><br />
      <sub><b>By Month (12-Month Breakdown)</b></sub>
    </td>
  </tr>
</table>

### Menu Bar Popover

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_rings_light.webp" alt="Menu Bar Popover - Rings (Light)" width="340" /><br />
      <sub><b>Menu Bar Popover — Rings (Light)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_bars_dark.webp" alt="Menu Bar Popover - Bars (Dark)" width="340" /><br />
      <sub><b>Menu Bar Popover — Bars (Dark)</b></sub>
    </td>
  </tr>
</table>

## Installation

1. Download the latest `GQuota-v*-macOS.dmg` from [GitHub Releases](https://github.com/raymao96/GQuota/releases).
2. Open the `.dmg` and drag **GQuota.app** into your **Applications** folder.
3. Launch **GQuota** from Applications. **Keep in Dock** is enabled by default so it opens the full Dashboard and stays in your Dock and menu bar (you can turn off **Keep in Dock** in Settings for menu-bar-only mode and press `⌘D` to open the Dashboard anytime). Future updates can be installed directly in-app via Sparkle 2.

### First-Time Launch (Gatekeeper Notice)

Because GQuota is currently distributed as an open-source, ad-hoc signed build (without a paid Apple Developer ID notarization certificate), macOS Gatekeeper will block the first launch with a warning such as *"GQuota cannot be opened because Apple cannot check it for malicious software"* or *"GQuota is damaged and can't be opened"*.

You only need to allow it once using **either** method:

- **Option 1 — Terminal (Recommended):**
  ```bash
  xattr -cr /Applications/GQuota.app
  ```
  Then open **GQuota** normally.
- **Option 2 — System Settings:**
  Go to **System Settings → Privacy & Security**, scroll down to the Security section, and click **Open Anyway** next to GQuota.

*(Optional)* You can verify the download integrity with the `.sha256` file attached to each release:
```bash
shasum -a 256 -c GQuota-v*-macOS.dmg.sha256
```

## Privacy & Security

- **Local-First, Zero Backend**: GQuota communicates directly from your Mac to Google's usage endpoints using your own local session — or runs completely offline in **Local-Only Mode**. There is no third-party relay server, analytics, or telemetry.
- **Read-Only & Redacted Diagnostics**: Quota checks and local token parsing are strictly read-only, and exported diagnostic reports automatically strip cookies, tokens, emails, conversation content, and local home paths.
- **Clean App Sandbox**: Runs inside macOS App Sandbox without App Group TCC prompts; local directory access requires explicit user authorization via macOS Security-Scoped Bookmarks.
- **Transparent Releases**: Release builds are compiled, tested, and packaged publicly via [GitHub Actions](.github/workflows/release-mac.yml).

## Build from Source

**Requirements**: macOS 14.0+, Xcode 16+ (Swift 6), and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
# 1. Generate the Xcode project
brew install xcodegen
xcodegen generate

# 2. Run core unit tests
swift test --package-path Packages/GQuotaCore

# 3. Open in Xcode and run the GQuotaMac scheme
open GQuota.xcodeproj
```

For versioning rules and automated DMG release steps, see [docs/RELEASE.md](docs/RELEASE.md).

## License

Licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE).
