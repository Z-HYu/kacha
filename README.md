<div align="center">

<img src="apps/kacha/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="104" height="104" alt="Kacha App Icon" />

# Kacha

**Snap, annotate, pin, scroll, and record — fast, native, and 100% offline.**

[![Desktop CI](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml/badge.svg)](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml)
![macOS 15+](https://img.shields.io/badge/macOS-15.0%2B-202923?logo=apple&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%20%2F%2011-202923?logo=windows&logoColor=white)
![Offline First](https://img.shields.io/badge/Privacy-100%25%20Offline-277B62)

**English** · [简体中文](README.zh-CN.md)

<p>
  <a href="#highlights">✨ Highlights</a> ·
  <a href="#features">📸 Features</a> ·
  <a href="#screenshots">🖼️ Screenshots</a> ·
  <a href="#shortcuts">⌨️ Shortcuts</a> ·
  <a href="#installation">📦 Install</a> ·
  <a href="#developers">🛠️ Developers</a>
</p>

<br />

<img src="docs/screenshots/workspace.png" alt="Kacha Workspace" width="880" />

</div>

---

<a id="highlights"></a>

## ✨ Highlights

| | |
| :--- | :--- |
| ⚡ **Native & Instant** | Quietly lives in your menu bar or system tray. Hit a hotkey, capture at full Retina / multi-DPI clarity, and jump right back to work. |
| 🔒 **Offline-First Privacy** | Screenshots, redaction, and OCR run entirely on your device. No accounts, no subscriptions, zero telemetry. |
| 🔕 **Zero Distractions** | Staged toolbars only appear when you need them. No noisy toast popups, no mandatory save dialogs blocking your flow. |
| 🌍 **Bilingual Ready** | Instant live switching between **System / 简体中文 / English** with zero restart. |

---

<a id="features"></a>

## 📸 What You Can Do

### 🎯 Smart Capture & Color Picker
- **Auto-snap regions**: Hover to detect windows, cards, and text blocks automatically; press `Tab` to cycle nested areas or drag freely.
- **Effortless resizing**: Drag inside to move, or drag any of the 4 corners / 4 edges to adjust — no accidental strokes while repositioning.
- **Magnifier loupe**: Zoom in pixel-by-pixel before selecting, and press `C` to copy the exact `#RRGGBB` color code.
- **Multi-monitor ready**: Follows your cursor seamlessly across displays and locks cleanly once you select.

### 🎨 Re-Editable Annotations & Soft Redaction
- **Inline on-canvas text**: Click anywhere to type directly on the image with live color/size preview and a drag handle to reposition.
- **Clean blur & mosaic**: Soft privacy blur that keeps edges smooth without leaking text underneath; 3 quick size dots control stroke width, font size, and redaction strength.
- **Edit anytime**: Click any committed shape, arrow, pen stroke, text, or blur block to **move, recolor, resize, double-click to re-edit text, or press `Delete`** — all with full Undo / Redo.

### 📜 Scrolling Capture & Screen Recording
- **Auto-scrolling long screenshots**: Pick any scrollable area and let Kacha scroll and stitch it automatically. Watch a compact live preview docked under the floating bar, then land **straight in the full annotation editor** when done.
- **MP4 / MOV / GIF recording**: Capture any region with optional system audio, microphone, and 30/60 fps — your last choices are remembered automatically.

### 📌 Borderless Pin, Offline OCR & Optional AI
- **In-place floating pins**: Pin any screenshot right where you captured it. Drag anywhere, **scroll to zoom (`0.25×`–`4×`)**, double-click or press `Esc` to dismiss, or right-click to copy, save, OCR, re-annotate, or ask AI.
- **Offline text extraction (OCR)**: Extract selectable Chinese & English text locally in one click.
- **Optional BYOK AI**: Bring your own OpenAI-compatible HTTPS API or local **Ollama / LM Studio** server. Disabled by default and only sends content when you explicitly click **Send**.

---

<a id="screenshots"></a>

## 🖼️ Screenshots

<div align="center">
  <img src="docs/screenshots/settings.png" alt="Kacha Settings" width="880" />
  <br />
  <sub>Clean desktop settings with keycap shortcut recording, auto-save folder, instant language switching, and optional BYOK AI.</sub>
</div>

---

<a id="shortcuts"></a>

## ⌨️ Shortcuts

| When | Shortcut | Action |
| :--- | :--- | :--- |
| 🌍 **Anywhere** | `⇧⌘A` / `Ctrl+Shift+A` *(customizable)* | Start capture — or press again to finish scrolling / recording |
| 🎯 **Before selecting** | `Tab` / `Shift+Tab` | Cycle detected regions (Text → Card → Window → Screen) |
| 🎨 **Before selecting** | `C` | Copy center pixel `#RRGGBB` hex color |
| ✅ **After selecting** | `Enter` / `⌘C` / `⌘S` | Copy to clipboard / Save As PNG |
| ↩️ **Editing** | `⌘Z` / `⌘⇧Z` / `Delete` | Undo / Redo / Delete selected annotation |
| ✍️ **Typing text** | `Enter` / `⌘+Enter` / `Esc` | New line / Commit text / Cancel |
| ❌ **Dismiss** | `Right-click` / `Esc` | Clear selection / Exit capture or close pinned window |

> [!TIP]
> Record any custom global shortcut (such as `⇧⌘4`, `⌃⌥S`, or `F2`) in **Settings → Global Capture Shortcut**.

---

<a id="installation"></a>

## 📦 Installation

- 🍎 **macOS 15+**: Download the `.dmg` installer, open it, and drag **`Kacha.app` → `Applications`**.
- 🪟 **Windows 10 / 11**: Run `Kacha-Setup-x64.exe` (standard per-user installer).

### 🔑 First-Time macOS Permissions
1. Click **Grant Screen Recording** in the Workspace — Kacha opens *System Settings* along with a floating **Permission Helper** card.
2. Simply **drag the `Kacha.app` icon from the helper card into the System Settings list** and toggle it on.
3. Automatic scrolling capture uses **Accessibility** permission, which can be granted the exact same way *(regular screenshots don't need it)*.

---

<a id="developers"></a>

## 🛠️ For Developers

Kacha is built with **Flutter 3.44** on top of native **Swift** (macOS 15+) and **C++20** (Windows) capture plugins. See [docs/architecture.md](docs/architecture.md) for the zero-copy rendering pipeline and system design.

<details>
<summary>🚀 <b>Run locally with Hot Reload</b></summary>

```sh
flutter pub get
cd apps/kacha
flutter run -d macos    # or: flutter run -d windows
```

Press `r` in the terminal for instant hot reload, or `R` for hot restart.

</details>

<details>
<summary>🔐 <b>macOS Dev Tip: Skip Repeated Screen Recording Prompts</b></summary>

1. **Terminal launches (`flutter run -d macos`)**: Grant Screen Recording once to your terminal app (`Terminal.app` / iTerm) in *System Settings → Privacy & Security → Screen & System Audio Recording* and restart the terminal.
2. **Standalone `.app` / DMG builds**: Create a local self-signed Code Signing certificate named **`Kacha Dev`** in Keychain Access (set Code Signing trust to *Always Trust*), then add a gitignored `apps/kacha/macos/Runner/Configs/LocalSigning.xcconfig`:
   ```xcconfig
   CODE_SIGN_IDENTITY = Kacha Dev
   CODE_SIGN_STYLE = Manual
   ```

</details>

<details>
<summary>📦 <b>Build Installers & Run Tests</b></summary>

```sh
# Build macOS drag-to-Applications DMG (outputs to dist/)
bash scripts/build_macos_desktop.sh

# Build Windows Release & installer
cd apps/kacha && flutter build windows --release
cd ../.. && powershell -File scripts/package_windows.ps1

# Static checks & Dart/Widget tests
flutter analyze
dart format --output=none --set-exit-if-changed apps/kacha/lib apps/kacha/test packages/annotation_engine packages/native_capture_kit/pigeons
flutter test packages/annotation_engine/test apps/kacha/test
```

</details>

---

<div align="center">
  <sub>More docs: <a href="docs/architecture.md">Architecture</a> · <a href="docs/implementation-status.md">Status</a> · <a href="docs/acceptance.md">Acceptance</a></sub>
</div>
