<div align="center">

<img src="docs/icons/GQuota-AppIcon-iOS-1024.png" alt="GQuota Icon" width="96" height="96" />

# GQuota

**Native macOS menu bar app & desktop widgets for tracking Gemini and Antigravity 5H & weekly quotas — local-first, read-only, and privacy-focused.**

[![Release](https://img.shields.io/github/v/release/raymao96/GQuota?style=flat-square&color=4f6ef7)](https://github.com/raymao96/GQuota/releases)
[![Platform](https://img.shields.io/badge/macOS-14.0%2B%20(Universal)-black?style=flat-square&logo=apple)](https://github.com/raymao96/GQuota/releases)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Native-F05138?style=flat-square&logo=swift&logoColor=white)](project.yml)
[![License](https://img.shields.io/badge/License-AGPL--3.0-10b981?style=flat-square)](LICENSE)

**English** · [繁體中文](README.zh-Hant.md)

[Features](#features) · [Screenshots](#screenshots) · [Installation](#installation) · [Privacy](#privacy--security) · [Build from Source](#build-from-source)

</div>

## Features

- **Dual-Pool Quota Tracking** — Monitor both **Gemini** and **Antigravity** 5-hour (`5H`) and weekly (`WEEK`) quotas side by side, complete with reset countdowns and pace indicators.
- **Native Menu Bar & Desktop Widgets** — Lightweight SwiftUI menu bar Spark Ring (with optional percentage readout) plus native WidgetKit desktop widgets.
- **Customizable Visuals** — Switch between **Rings** and **Bars** styles, **Remaining / Used** display modes, and **Light / Dark / System** themes.
- **Optional Local Token Stats** — View read-only daily and weekly local Antigravity token totals via explicit, user-authorized folder access.
- **Multilingual Support** — Built-in English, 繁體中文, and 简体中文 interfaces.
- **Universal macOS Binary** — Native support for both Apple Silicon (`arm64`) and Intel (`x86_64`) Macs on macOS 14.0 Sonoma and later.

## Screenshots

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_rings_light.png" alt="Menu Bar Popover - Rings (Light)" width="340" /><br />
      <sub><b>Menu Bar Popover — Rings (Light)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/menubar_popover_bars_dark.png" alt="Menu Bar Popover - Bars (Dark)" width="340" /><br />
      <sub><b>Menu Bar Popover — Bars (Dark)</b></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/previews/style_a_rings_large_dark.png" alt="Desktop Widget - Rings (Dark)" width="340" /><br />
      <sub><b>Desktop Widget — Rings (Dark)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/previews/style_b_bars_widget_dark.png" alt="Desktop Widget - Bars (Dark)" width="340" /><br />
      <sub><b>Desktop Widget — Bars (Dark)</b></sub>
    </td>
  </tr>
</table>

## Installation

1. Download the latest `GQuota-v*-macOS.dmg` from [GitHub Releases](https://github.com/raymao96/GQuota/releases).
2. Open the `.dmg` and drag **GQuota.app** into your **Applications** folder.
3. Launch **GQuota** from Applications (it lives in your menu bar).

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

- **Local-First, Zero Backend**: GQuota communicates directly from your Mac to Google's usage endpoints using your own local session. There is no third-party relay server, analytics, or telemetry.
- **Read-Only**: Quota checks and optional local token parsing are strictly read-only.
- **App Sandbox**: Runs inside macOS App Sandbox; local directory access requires explicit user authorization via macOS Security-Scoped Bookmarks.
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
