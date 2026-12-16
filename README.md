<div align="center">

<img src="apps/kacha/assets/app_icon.png" width="76" height="76" alt="" />

# Kacha

**Capture a scrolling page, mark the detail that matters, and paste it into a bug report.**

A screenshot and screen recording tool for macOS and Windows with floating pins and offline OCR.

[**简体中文**](README.zh-CN.md) · [Get started](#installation) · [Shortcuts](#shortcuts) · [Report a problem](https://github.com/Z-HYu/kacha/issues/new?template=capture.yml) · [Build from source](#developers)

<img src="docs/screenshots/editor-en.png" alt="Kacha's screenshot editor with a red arrow and rectangle highlighting a 286 ms spike in a sample chart" width="960" />

</div>

**Try it on the chart above.** Press `⇧⌘A` on Mac or `Ctrl+Shift+A` on Windows. Drag around the chart, mark the peak with the arrow tool, then press `Enter` to copy. Paste into an issue or a message.

If Kacha helps, **Star** [the repository](https://github.com/Z-HYu/kacha) to find it again. For new versions, choose **Watch → Custom → Releases → Apply** or follow the [release feed](https://github.com/Z-HYu/kacha/releases.atom).

<a id="installation"></a>

## Get started

[![Desktop CI](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml/badge.svg)](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml)

Kacha is in development. [Check Releases](https://github.com/Z-HYu/kacha/releases) for published builds. If no release is available, [build locally](#developers) or sign in to GitHub, open the latest successful **main** run in [Desktop CI](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml?branch=main), and unzip the matching artifact.

| System | Test build | First launch |
| --- | --- | --- |
| macOS 15+ | `kacha-macOS` → `dist/Kacha-dev.dmg` | Drag Kacha into Applications. In Workspace, click **Grant Screen Recording** and follow the system prompts. |
| Windows 10 (build 19044+) or 11, x64 | `kacha-Windows` → `dist/Kacha-Setup-x64.exe` | Install for your user account and launch Kacha from Start. |

These development builds may trigger OS security warnings. The macOS test build is not notarized. Windows builds pass CI but still need on-device testing. [See what has been verified](docs/implementation-status.md).

<a id="features"></a>

## Three ways to use Kacha

- **Share a long page.** Choose **Scrolling Capture**, select the scrolling content without the browser toolbar, then press `Enter`. Annotate the stitched image before copying it. Automatic scrolling on macOS requires the desktop build and Accessibility permission.
- **Keep a reference in view.** Pin a design next to your app, scroll over the pin to zoom, and double-click to dismiss. To copy text from a screenshot, use **Extract Text** for on-device Chinese and English OCR.
- **Show a bug in motion.** Record a region as a GIF or MP4, or choose MOV on macOS. Video recording supports optional system audio and microphone input.

**Editing a screenshot?** Click a shape or arrow to move or recolor it, double-click text to revise it, or brush over an area with blur or mosaic. Crop out sensitive information before posting.

Capture and OCR work without an account or network connection. AI is optional and disabled by default. When you click **Send**, Kacha sends the chosen text or image to the endpoint you configured. You can use an OpenAI-compatible HTTPS endpoint or a local server such as Ollama.

<a id="shortcuts"></a>

## Shortcuts

| Task | macOS | Windows |
| --- | --- | --- |
| Start capture or finish scrolling / recording | `⇧⌘A` | `Ctrl+Shift+A` |
| Cycle detected regions before selecting | `Tab` / `Shift+Tab` | `Tab` / `Shift+Tab` |
| Copy the pixel color before selecting | `C` | `C` |
| Copy screenshot / save PNG | `⌘C` / `⌘S` | `Ctrl+C` / `Ctrl+S` |
| Undo / redo | `⌘Z` / `⇧⌘Z` | `Ctrl+Z` / `Ctrl+Shift+Z` |
| Delete selected annotation / cancel | `Delete` / `Esc` | `Delete` / `Esc` |

If another app uses the shortcut, change it in **Settings → Global Capture Shortcut**.

<a id="screenshots"></a>

<details>
<summary>Workspace and settings</summary>

![Capture, OCR, pinning and recording in the Kacha workspace](docs/screenshots/workspace.png)

![Keyboard shortcut, language, save location and optional AI settings](docs/screenshots/settings.png)

</details>

<a id="developers"></a>

## 🛠️ For Developers

Kacha is built with **Flutter 3.44** on top of native **Swift** (macOS 15+) and **C++20** (Windows) capture plugins. See [docs/architecture.md](docs/architecture.md) for details on native capture, texture rendering and memory use.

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
