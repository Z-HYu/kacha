<div align="center">

<img src="apps/kacha/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="108" height="108" alt="Kacha App Icon" />

# Kacha

**Lightweight, offline-first desktop screenshot, annotation, pin, scrolling capture, and screen recording tool.**

Flutter desktop UI × native zero-copy capture pipeline for macOS 15+ and Windows 10/11

[![Desktop CI](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml/badge.svg)](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml)
![macOS 15+](https://img.shields.io/badge/macOS-15.0%2B-202923?logo=apple&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2021H2%2B%20%2F%2011-202923?logo=windows&logoColor=white)
![Flutter 3.44](https://img.shields.io/badge/Flutter-3.44.0-277B62?logo=flutter&logoColor=white)
![Offline First](https://img.shields.io/badge/Privacy-Offline--First%20%7C%20No%20Telemetry-277B62)

<p>
  <a href="#why-kacha">Why Kacha</a> ·
  <a href="#features">Features</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#keyboard-shortcuts">Shortcuts</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#development">Development</a>
</p>

<br />

<img src="docs/screenshots/workspace.png" alt="Kacha Workspace" width="880" />

</div>

---

## Why Kacha

Many cross-platform capture tools either ship a heavy Electron shell with noticeable latency, or lock basic workflows behind cloud accounts and subscriptions. **Kacha** pairs native OS screen-capture performance with a clean, distraction-free desktop interface:

| Principle | How Kacha Delivers |
| --- | --- |
| **Native Speed & Retina Fidelity** | Captured frames stay in native GPU textures (`CVPixelBuffer` / `ID3D11Texture2D`) without copying raw pixels over Dart channels. Annotations render onto a transparent overlay and are composited **1:1 at physical Retina / mixed-DPI resolution** on export. |
| **Zero-Friction Desktop UX** | Quietly lives in the menu bar / system tray. Trigger capture anywhere with a customizable global shortcut, complete your edit, and return immediately to your previous app. Staged toolbars stay out of the way before selection, and **zero noisy toast popups** ever interrupt you. |
| **Offline-First Privacy** | Screenshots, annotations, pixel-level redaction, and Chinese/English OCR run **100% locally with zero telemetry and no account**. Optional BYOK AI supports any OpenAI-compatible HTTPS endpoint or local **Ollama / LM Studio** server and only sends data when you explicitly click **Send**. |
| **Complete Capture Workflow** | One cohesive app covers region snapping, re-editable vector annotations, inline text boxes, borderless scroll-to-zoom screen pins, automatic scrolling capture straight into the editor, and MP4/MOV/GIF recording. |

---

## Features

### 1. Smart Region Snapping & Pixel Color Picker
- **Automatic element detection**: Hover over windows, UI cards, or text blocks to snap automatically with subtle dimension/type tags; press `Tab` / `Shift+Tab` to cycle through nested regions or drag freely at any time.
- **Intuitive selection editing**: After confirming a selection, drag inside to move or drag any of the **4 corners / 4 edges** to resize with dynamic cursor feedback—never accidentally drawing strokes while repositioning.
- **11×11 magnification loupe**: Live pixel-level zoom before selection; press **`C`** to copy the center pixel's `#RRGGBB` hex color.
- **Seamless multi-display support**: Each display freezes independently while a single Flutter overlay follows your cursor across monitors until you lock a selection.

### 2. Inline Text, Soft Privacy Redaction & Re-Editable Annotations
- **On-canvas inline text**: Click anywhere to insert a transparent WYSIWYG text box with matching color and size, multi-line input, a 6-dot drag handle to reposition live, and `⌘+Enter` or outside-click to commit.
- **Context-aware privacy blur & mosaic**: Native CoreImage / CPU filters sample real surrounding context pixels so **blur edges stay smooth without leaking text strokes**. The 3 toolbar size dots directly control stroke width, font size, blur radius (`7 / 10 / 15`), and mosaic block size (`8 / 12 / 18`).
- **Secondary editing of committed annotations**: Click any committed rectangle, arrow, pen stroke, text label, or redaction block to select it—**drag to move, recolor, adjust size/strength, double-click to edit text inline, or press `Delete` / `Backspace`** to remove it. Backed by full snapshot history (`⌘Z` / `⌘⇧Z`).

### 3. Automatic Scrolling Capture & Region Recording
- **Scrolling capture straight to editor**: Select any vertically scrollable area and Kacha automatically scrolls and incrementally stitches frames until the bottom is reached. A compact floating toolbar docks a live scaled preview directly underneath on the right; upon completion, the stitched long image **opens directly in the full annotation editor** (pre-selected) with zero modal save dialogs.
- **MP4 / MOV / GIF region recording**: Toggle system audio, microphone, 30/60 fps, and format inline with remembered preferences. GIFs stream-encode using real capture timestamps; press your global hotkey again at any time to finish and save.

### 4. Borderless Screen Pins, Offline OCR & Optional BYOK AI
- **Borderless in-place Pin**: Float any capture right where you took it—drag anywhere, **scroll to zoom (`0.25×`–`4×`)**, double-click or press `Esc` to close, or right-click to copy, save PNG, extract text, re-annotate, ask AI, or reset size.
- **Offline OCR**: Native Swift Vision (`RecognizeTextRequest`) on macOS and WinRT `OcrEngine` on Windows for fast, local text extraction.
- **Optional BYOK AI & Instant Bilingual UI**: Connect any OpenAI-compatible HTTPS API or local `http://localhost` server (e.g., Ollama); API keys are stored in macOS Keychain / Windows Credential Manager. Switch live between **System / 简体中文 / English** in Settings with zero restart.

---

## Screenshots

<div align="center">

### Clean Desktop Preferences & Instant i18n
<img src="docs/screenshots/settings.png" alt="Kacha Settings" width="880" />

</div>

---

## Keyboard Shortcuts

| Context | Shortcut | Action |
| --- | --- | --- |
| **Global** | `⇧⌘A` / `Ctrl+Shift+A` (customizable) | Start capture from anywhere; press again during scroll/recording to finish |
| **Before Selection** | `Tab` / `Shift+Tab` | Cycle nested detected regions (Text → Card → Window → Full Screen) |
| **Before Selection** | `C` | Copy center pixel `#RRGGBB` hex color from the loupe |
| **Confirm / Export** | `Click` / `Enter` | Confirm highlighted region; once selected, `Enter` runs the primary action (Copy) |
| **Clipboard / File** | `⌘C` / `⌘S` | Copy to clipboard / Save As PNG |
| **History & Delete** | `⌘Z` / `⌘⇧Z` / `Delete` | Undo / Redo / Delete the selected committed annotation |
| **Inline Text** | `Enter` / `⌘+Enter` / `Esc` | New line / Commit text / Cancel text input |
| **Dismiss** | `Right-click` / `Esc` | Clear active selection (right-click) / Exit capture or close pinned window (`Esc`) |

> [!TIP]
> Open **Settings → Global Capture Shortcut** and click the keycap recorder to bind any custom combination (e.g. `⇧⌘4`, `⌃⌥S`, `F2`) with immediate conflict detection.

---

## Installation

### Desktop Installers
- **macOS 15+**: Download the DMG release, open it, and drag **`Kacha.app` into `Applications`**.
- **Windows 10 21H2+ / 11**: Run `Kacha-Setup-x64.exe` (per-user install with standard uninstaller).

### macOS First-Run Permissions (Drag-to-Grant)
1. Click **Grant Screen Recording** in the Workspace. Kacha opens *System Settings → Screen & System Audio Recording* alongside a floating **`Kacha Permission Helper`** card;
2. Drag the **`Kacha.app` icon directly from the helper card into the System Settings list** and toggle it on (relaunch if macOS prompts);
3. For automatic scrolling capture, grant **Accessibility** permission the same way (only needed for non-sandboxed desktop builds; regular screenshots do not require it).

> [!IMPORTANT]
> **Privacy Boundary**: Kacha ships with zero analytics or telemetry. Captures, redactions, and OCR stay entirely on device. AI is disabled by default and never transmits content until you explicitly click **Send** in the Ask AI dialog (with credentialed redirects blocked).

---

## Architecture

### Zero-Copy Preview, Transparent Editing, Native 1:1 Export

```mermaid
flowchart LR
    A["Screen Capture<br/>macOS ScreenCaptureKit<br/>Windows DXGI / WGC"] -->|"Zero-copy GPU texture"| B["FlutterTexture<br/>Single Cross-Display Editor"]
    B -->|"11×11 pixel patch only"| C["Native Pixel Sampler<br/>Loupe & HEX Picker"]
    B -->|"Transparent vector PNG + redaction rects"| D["Native 1:1 Physical Compositor<br/>CoreImage / Direct2D"]
    D --> E["Clipboard / PNG File<br/>Screen Pin / Offline OCR / AI"]
```

### Platform Native Capabilities

| Subsystem | macOS 15+ (Swift) | Windows 10/11 (C++20) |
| --- | --- | --- |
| **Single-Frame Capture** | `SCScreenshotManager` → `CVPixelBuffer` | DXGI Desktop Duplication → `ID3D11Texture2D` |
| **Region Detection** | `CGWindowList` + Vision rectangle/text detection | `EnumWindows` / DWM + edge analysis + WinRT OCR |
| **Privacy Filters & Export** | CoreImage padded context filters + CoreGraphics 1:1 export | Multi-pass CPU context filters + WIC / GDI+ export |
| **Automatic Scrolling** | Click-through frame + `SCStream` + shared C++ stitcher | Click-through frame + WGC + shared C++ stitcher |
| **Recording & GIF** | `SCRecordingOutput` (H.264 + system/mic audio) + streaming GIF | WGC + Media Foundation + WASAPI + streaming GIF |
| **Offline OCR** | Swift Vision `RecognizeTextRequest` | WinRT `Windows.Media.Ocr.OcrEngine` |
| **Pin / Hotkey / Secrets** | Borderless `NSPanel` / Carbon HotKey / Keychain | `WS_EX_TOPMOST` / Win32 `RegisterHotKey` / CredMan |

### Repository Layout

```text
apps/kacha/                   Flutter desktop app, bundled Noto Sans SC font, macOS & Windows runners
packages/annotation_engine/   Vector rendering, hit-testing, snapshot undo stack, Retina offscreen export
packages/native_capture_kit/  Pigeon cross-platform contract, Swift/C++ backends, shared stitcher & GIF encoder
scripts/                      macOS drag-to-Applications DMG builder, Windows installer script, native tests
tests/                        Shared C++ algorithm tests & macOS native regression suites
.github/workflows/ci.yml      Automated macOS 15 & Windows build, test, and packaging CI
```

---

## Development

### Prerequisites
- **Flutter 3.44.0 / Dart 3.12+**
- **macOS**: macOS 15+, Xcode
- **Windows**: Visual Studio C++ desktop workload (C++20 / Windows SDK), Inno Setup 6 (for packaging)

### Hot-Reload Dev Loop

```sh
flutter pub get
cd apps/kacha
flutter run -d macos    # or flutter run -d windows
```

Press `r` in the terminal for sub-second hot reload, or `R` for hot restart.

<details>
<summary><b>macOS Dev Tip: Avoid Repeated Screen Recording Re-Authorization</b></summary>

1. **When running `flutter run -d macos` from Terminal**:  
   macOS TCC attributes Screen Recording to the responsible parent process (e.g., `Terminal.app`). Grant Screen Recording once to your terminal app in *System Settings → Privacy & Security → Screen & System Audio Recording* and restart the terminal.

2. **Keeping permissions across local `.app` / DMG rebuilds**:  
   Ad-hoc signing (`-`) changes the binary CDHash on every rebuild. Create a free local self-signed Code Signing certificate:
   - Open **Keychain Access → Certificate Assistant → Create a Certificate**, set Name to **`Kacha Dev`** and Certificate Type to **Code Signing**;
   - Double-click **`Kacha Dev`**, expand **Trust**, and set **Code Signing** to **Always Trust**;
   - Create `apps/kacha/macos/Runner/Configs/LocalSigning.xcconfig` (gitignored, does not affect CI):
     ```xcconfig
     CODE_SIGN_IDENTITY = Kacha Dev
     CODE_SIGN_STYLE = Manual
     ```
   - Both `flutter build macos` and `bash scripts/build_macos_desktop.sh` will automatically sign with `Kacha Dev`, preserving TCC grants across rebuilds.

</details>

<details>
<summary><b>Build Installers (macOS Drag-to-Applications DMG / Windows Setup)</b></summary>

```sh
# macOS: build non-sandboxed desktop app and visual drag-to-Applications DMG (outputs to dist/)
bash scripts/build_macos_desktop.sh

# Optional: sign & notarize for distribution
# DEVELOPER_ID_APPLICATION="Developer ID Application: ..." NOTARY_PROFILE="..." bash scripts/build_macos_desktop.sh

# Windows: build Release and package Inno Setup installer
cd apps/kacha && flutter build windows --release
cd ../.. && powershell -File scripts/package_windows.ps1
```

</details>

<details>
<summary><b>Local Verification & Test Suite (Matches CI)</b></summary>

```sh
# 1. Regenerate and verify Pigeon bindings
dart run pigeon --input packages/native_capture_kit/pigeons/capture_api.dart

# 2. Static analysis, formatting, and Dart / Widget tests
flutter analyze
dart format --output=none --set-exit-if-changed apps/kacha/lib apps/kacha/test packages/annotation_engine packages/native_capture_kit/pigeons
flutter test packages/annotation_engine/test apps/kacha/test

# 3. Shared C++ algorithm tests
cmake -S tests -B build/native-tests
cmake --build build/native-tests --config Release
ctest --test-dir build/native-tests -C Release --output-on-failure

# 4. macOS native regression tests
bash scripts/test_macos_regions.sh
bash scripts/test_macos_live.sh
bash scripts/test_automatic_scroll.sh
```

</details>

---

## Documentation & Current Status

- Detailed design notes and verification logs: [Architecture](docs/architecture.md) · [Implementation Status](docs/implementation-status.md) · [Acceptance Checklist](docs/acceptance.md) · [Original Requirements](docs/original-requirements.txt).
- **Known limits**: In-memory session history retains the latest 8 captures; scrolling capture caps at `30,000 px` / `32M` pixels; GIF recording caps at 900 frames / 60s / 128 MB (RGB332 quantization); full Windows hardware matrix testing and Apple Developer ID notarization are pending.
- No open-source license has been granted for this repository yet.
