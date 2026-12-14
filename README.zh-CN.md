<div align="center">

<img src="apps/kacha/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="104" height="104" alt="Kacha 咔嚓图标" />

# Kacha · 咔嚓

**截图、标注、贴图、长截图与录屏 —— 轻巧原生，100% 离线优先。**

[![Desktop CI](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml/badge.svg)](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml)
![macOS 15+](https://img.shields.io/badge/macOS-15.0%2B-202923?logo=apple&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%20%2F%2011-202923?logo=windows&logoColor=white)
![Offline First](https://img.shields.io/badge/隐私-100%25%20离线处理-277B62)

[English](README.md) · **简体中文**

<p>
  <a href="#highlights">✨ 产品亮点</a> ·
  <a href="#features">📸 核心功能</a> ·
  <a href="#screenshots">🖼️ 界面预览</a> ·
  <a href="#shortcuts">⌨️ 快捷键</a> ·
  <a href="#installation">📦 安装使用</a> ·
  <a href="#developers">🛠️ 开发者</a>
</p>

<br />

<img src="docs/screenshots/workspace.png" alt="Kacha 工作台" width="880" />

</div>

---

<a id="highlights"></a>

## ✨ 产品亮点

| | |
| :--- | :--- |
| ⚡ **原生极速 · 高清无损** | 菜单栏 / 系统托盘静默常驻，随时快捷键呼出；Retina 与多屏高分屏下保持原始清晰度，随截随用。 |
| 🔒 **完全离线 · 零打扰** | 截图、打码、贴图与中英文字识别全部在本机离线完成。无需登录、无订阅、零遥测统计。 |
| 🔕 **专注流畅的交互** | 工具栏按阶段出现，未选区前极简克制；无多余 Toast 提示弹窗，长截图完成后直进编辑，不中断思路。 |
| 🌍 **中英双语实时切换** | 内置 **跟随系统 / 简体中文 / English**，设置页一键即时生效，无需重启应用。 |

---

<a id="features"></a>

## 📸 核心功能

### 🎯 智能选区与取色
- **自动吸附识别**：鼠标悬停即可识别窗口、卡片与文字区块；按 `Tab` 切换嵌套层级，随时自由拖拽框选。
- **直觉化调整选区**：选区后拖动内部平移，拖动四角或四边精准缩放，不再误触画笔。
- **像素级放大镜**：选区前实时跟随放大，按 `C` 一键复制中心像素的 `#RRGGBB` 色值。
- **多屏无缝切换**：跨显示器自动跟随鼠标，框选后自动锁定当前屏幕。

### 🎨 可二次编辑标注与柔和打码
- **画布原位输入文字**：点击画面直接插入透明文本框，颜色字号所见即所得，自带拖拽手柄随时调整位置。
- **自然柔和的隐私打码**：支持柔和毛玻璃模糊与像素马赛克，边缘顺滑不漏字；工具栏 3 档圆点直接调节粗细、字号与打码强度。
- **落画后随时再改**：单击任意已画好的方框、箭头、画笔、文字或打码块，即可**拖动位置、换色、调大小、双击改字或按 `Delete` 单独删除**，全程支持撤销与重做。

### 📜 自动长截图与区域录屏
- **自动滚屏长截图**：框选可滚动区域后自动滚动并拼接长图；顶部紧凑悬浮条右侧附带实时缩放预览，完成后**直接进入完整标注编辑器**，无需先弹保存框。
- **MP4 / MOV / GIF 区域录屏**：支持按需勾选系统声音、麦克风与 30/60fps，自动记忆上次配置，再次按全局快捷键即可一键结束。

### 📌 无边框贴图、离线 OCR 与可选 AI
- **原地无边框贴图**：在截图原位直接悬浮置顶；支持拖动、**滚轮无级缩放（`0.25×`–`4×`）**、双击或 `Esc` 关闭，右键可复制、保存、提取文字、重新标注或询问 AI。
- **本机离线 OCR**：一键提取图片中的中英文文字，纯本地快速识别。
- **可选自带密钥 AI**：支持 OpenAI 兼容接口及本机 **Ollama / LM Studio**；默认关闭，只有主动点击「发送」才会提交内容。

---

<a id="screenshots"></a>

## 🖼️ 界面预览

<div align="center">
  <img src="docs/screenshots/settings.png" alt="Kacha 设置界面" width="880" />
  <br />
  <sub>清爽的桌面端设置页：键帽式快捷键录制、自动保存目录、中英文实时切换与可选 AI 配置。</sub>
</div>

---

<a id="shortcuts"></a>

## ⌨️ 快捷键

| 场景 | 快捷键 | 作用 |
| :--- | :--- | :--- |
| 🌍 **全局** | `⇧⌘A` / `Ctrl+Shift+A` *（可自定义）* | 随时开始截图；长截图或录屏中再次按下直接完成 |
| 🎯 **选区前** | `Tab` / `Shift+Tab` | 在嵌套识别区域间切换（文字 → 卡片 → 窗口 → 全屏） |
| 🎨 **选区前** | `C` | 复制放大镜中心像素的 `#RRGGBB` 色值 |
| ✅ **选区后** | `Enter` / `⌘C` / `⌘S` | 复制到剪贴板 / 另存为 PNG |
| ↩️ **编辑标注** | `⌘Z` / `⌘⇧Z` / `Delete` | 撤销 / 重做 / 删除当前选中的标注 |
| ✍️ **原位输字** | `Enter` / `⌘+Enter` / `Esc` | 换行 / 提交文字 / 取消输入 |
| ❌ **取消关闭** | `右键` / `Esc` | 取消当前选区 / 退出截图或关闭贴图 |

> [!TIP]
> 在 **设置 → 全局截图快捷键** 中，点击录制槽即可自由录入任意组合键（如 `⇧⌘4`、`⌃⌥S`、`F2`）。

---

<a id="installation"></a>

## 📦 安装使用

- 🍎 **macOS 15+**：下载 `.dmg` 安装包，打开后将 **`Kacha.app` 拖入 `Applications`** 即可。
- 🪟 **Windows 10 / 11**：运行 `Kacha-Setup-x64.exe` 按引导安装。

### 🔑 macOS 首次权限授权（支持拖拽添加）
1. 在工作台点击 **开启屏幕录制权限**，Kacha 会自动打开系统设置，并在右侧弹出悬浮的 **授权助手** 卡片。
2. 直接将卡片中的 **`Kacha.app` 图标拖进系统设置列表** 并打开开关即可。
3. 使用自动长截图时，按同样方式授予 **辅助功能** 权限*（普通截图无需此权限）*。

---

<a id="developers"></a>

## 🛠️ 开发者

Kacha 基于 **Flutter 3.44** 搭配原生 **Swift**（macOS 15+）与 **C++20**（Windows）捕获插件构建。完整技术架构与零拷贝管线设计请参阅 [docs/architecture.md](docs/architecture.md)。

<details>
<summary>🚀 <b>本地热重载运行</b></summary>

```sh
flutter pub get
cd apps/kacha
flutter run -d macos    # Windows 使用 flutter run -d windows
```

运行后在终端按 `r` 即可热重载，按 `R` 热重启。

</details>

<details>
<summary>🔐 <b>macOS 开发期免反复重新授权</b></summary>

1. **终端启动（`flutter run -d macos`）**：在 *系统设置 → 隐私与安全性 → 录屏与系统录音* 中为当前终端应用（如 `Terminal.app`）勾选一次权限并重启终端即可。
2. **独立打包 `.app` / DMG 保持权限**：在钥匙串访问中新建名为 **`Kacha Dev`** 的本地自签名代码签名证书（将代码签名设为*始终信任*），然后创建 gitignore 忽略文件 `apps/kacha/macos/Runner/Configs/LocalSigning.xcconfig`：
   ```xcconfig
   CODE_SIGN_IDENTITY = Kacha Dev
   CODE_SIGN_STYLE = Manual
   ```

</details>

<details>
<summary>📦 <b>打包安装包与运行测试</b></summary>

```sh
# 打包 macOS 拖拽安装 DMG（输出到 dist/）
bash scripts/build_macos_desktop.sh

# 构建 Windows Release 并打包安装程序
cd apps/kacha && flutter build windows --release
cd ../.. && powershell -File scripts/package_windows.ps1

# 静态分析、格式化校验与测试
flutter analyze
dart format --output=none --set-exit-if-changed apps/kacha/lib apps/kacha/test packages/annotation_engine packages/native_capture_kit/pigeons
flutter test packages/annotation_engine/test apps/kacha/test
```

</details>

---

<div align="center">
  <sub>延伸文档：<a href="docs/architecture.md">技术架构</a> · <a href="docs/implementation-status.md">实施状态</a> · <a href="docs/acceptance.md">验收清单</a></sub>
</div>
