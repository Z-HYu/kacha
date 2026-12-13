<div align="center">

<img src="apps/kacha/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" width="112" height="112" alt="Kacha 咔嚓 App Icon" />

# Kacha · 咔嚓

**轻巧、离线优先的跨平台桌面截图、标注、贴图、长截图与录屏工具**

Flutter 桌面交互界面 × macOS 15+ / Windows 原生零拷贝屏幕捕获管线

[![Desktop CI](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml/badge.svg)](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml)
![macOS 15+](https://img.shields.io/badge/macOS-15.0%2B-202923?logo=apple&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2021H2%2B%20%2F%2011-202923?logo=windows&logoColor=white)
![Flutter 3.44](https://img.shields.io/badge/Flutter-3.44.0-277B62?logo=flutter&logoColor=white)
![Offline First](https://img.shields.io/badge/Privacy-Offline--First%20%7C%20No%20Telemetry-277B62)

<p>
  <a href="#为什么选择-kacha">为什么选择 Kacha</a> ·
  <a href="#核心体验">核心体验</a> ·
  <a href="#快捷键速查">快捷键速查</a> ·
  <a href="#安装与使用">安装与使用</a> ·
  <a href="#技术架构">技术架构</a> ·
  <a href="#本地开发与构建">本地开发</a>
</p>

</div>

---

## 为什么选择 Kacha

很多跨平台截图工具要么基于 Electron 内存占用高、呼出卡顿，要么强制云端账号与付费订阅。**Kacha** 把原生系统捕获性能与现代桌面交互结合在一起：

| 维度 | Kacha 的做法 |
| --- | --- |
| **极速与画质** | 屏幕帧停留于原生 GPU 纹理（`CVPixelBuffer` / `ID3D11Texture2D`），原图不跨 Dart 通道；标注层离屏透明渲染，导出时由原生按 Retina / 混合 DPI 物理像素 **1:1 无损合成**。 |
| **顺手无打扰** | 菜单栏 / 托盘静默常驻；全局热键直进截图，完成即回原应用；未选区前仅显示精简模式栏，选区后展开工具栏并自动避让屏幕边界；**零冗余 Toast 弹窗打扰**。 |
| **完全离线可控** | 截图、标注、马赛克/模糊与中英 OCR 全部本机离线完成，**无遥测、无需登录**；AI 仅作为可选 BYOK 能力，支持远端 HTTPS 与本机 **Ollama / LM Studio**，必须主动点击“发送”才发出请求。 |
| **全链路闭环** | 一套工具覆盖区域截图、自动区块吸边、二次可编辑标注、原位文本框、无边框滚轮贴图、自动长截图直进编辑、MP4/MOV/GIF 区域录屏。 |

---

## 核心体验

### 1. 智能选区与像素取色
- **自动区块识别**：悬停自动高亮窗口、矩形卡片与文字段落，左上角展示轻量语义与尺寸标签；`Tab` / `Shift+Tab` 切换嵌套层级，随时可自由拖拽拉框或微调。
- **符合直觉的选区操控**：框选后默认进入自由移动态（拖选区内部平移、拖 **4 角 / 4 边** 单向或等比缩放，动态光标反馈），不再一拖就误画红框。
- **11×11 放大镜取色**：选区前跟随像素级放大镜，按 **`C`** 一键复制中心像素 HEX 色值。
- **多屏无缝衔接**：每块显示器独立冻结画面，单 Flutter 交互窗在未选区前随鼠标跨屏迁移，框选后自动锁屏。

### 2. 原位文本、柔和打码与标注二次编辑
- **原位文本标注**：点击画面直接原地插入透明文本框，颜色与字号 1:1 所见即所得，支持多行输入、左侧 6 点手柄实时拖动位置、`⌘+Enter` 或点击空白处落画。
- **原生像素级隐私脱敏**：支持马赛克与柔和毛玻璃模糊，采样真实周边上下文，**边缘不拉丝、不漏字**；工具栏 3 档圆点直接联动线宽、字号、模糊半径（`7 / 10 / 15`）与马赛克颗粒度（`8 / 12 / 18`）。
- **已落画标注二次编辑**：无需按顺序硬撤——单击任意已落画的方框、箭头、画笔、文字或打码块即可高亮选中，直接**拖拽移动、改色、调粗细/强度、双击原地改字**或按 **`Delete` / `Backspace`** 单独删除；基于快照历史栈，每一步都支持完整 `⌘Z` / `⌘⇧Z` 撤销重做。

### 3. 自动长截图 & 区域录屏
- **自动长截图直进编辑**：框选垂直滚动区域后由 Kacha 自动发送滚轮事件并逐段增量拼接，到底自动结束；采集过程顶部为无标题栏紧凑悬浮条，**缩放实时预览停靠在工具栏下方右侧**；完成后**不弹保存框，直接进入可滚动标注编辑器**，默认全选整图，与普通截图一样支持画笔、文字、打码、复制、贴图、OCR 与保存。
- **MP4 / MOV / GIF 区域录屏**：工具栏内联记忆系统音、麦克风、30/60fps 与封装格式选项，无需每次弹窗重选；GIF 按真实捕获时间戳直接流式编码；录制期间再次按全局热键可直接结束保存。

### 4. 无边框原地贴图、离线 OCR 与自带密钥 AI
- **无边框贴图（Pin）**：按选区原位无缝悬浮置顶，支持整图拖动、**鼠标滚轮平滑缩放（`0.25×`–`4×`）**、双击或 `Esc` 关闭；右键支持复制、另存为 PNG、提取文字、自动全选重新标注、询问 AI 与重置大小。
- **离线中英 OCR**：macOS 使用 Swift Vision（`RecognizeTextRequest`），Windows 使用 WinRT `OcrEngine`，离线快速提取可选中文本。
- **可选 BYOK AI 分析**：支持任何 OpenAI 兼容 `HTTPS` 接口或本机 `http://localhost` 服务（如 Ollama）；纯图/图表无文字时自动勾选发送图片；API Key 存于系统 Keychain / Windows 凭据管理器。

---

## 快捷键速查

| 阶段 / 场景 | 快捷键 | 作用 |
| --- | --- | --- |
| **全局** | 默认 `⌘⇧A` / `Ctrl+Shift+A`（支持自定义录制） | 后台直接唤起截图；长截图 / 录屏进行中按下直接完成结束 |
| **选区前** | `Tab` / `Shift+Tab` | 在嵌套候选区块（文字 → 卡片 → 窗口 → 全屏）间切换 |
| **选区前** | `C` | 复制放大镜当前中心像素的 `#RRGGBB` 色值 |
| **选区确认** | `单击` / `Enter` | 确认当前高亮选区；已选区后按 `Enter` 执行主动作（默认复制） |
| **编辑与导出** | `⌘C` / `⌘S` | 复制到剪贴板 / 弹出另存为 PNG 对话框 |
| **历史与删除** | `⌘Z` / `⌘⇧Z` / `Delete` | 撤销 / 重做 / 删除当前选中的已落画标注 |
| **原位输入文字** | `Enter` / `⌘+Enter` / `Esc` | 换行 / 提交文字 / 取消本次文字输入 |
| **取消与关闭** | `右键` / `Esc` | 选区态右键取消当前选区；`Esc` 退出截图或关闭置顶贴图 |

> [!TIP]
> 在工作台左侧 **设置 → 全局截图快捷键** 中，点击录制槽即可按下任意自定义组合键（如 `⌘⇧4`、`⌃⌥S`、`F2` 等），即时独占注册并检测冲突。

---

## 安装与使用

### 下载安装
- **macOS 15+**：下载构建产物 DMG，双击打开后将 **`Kacha.app` 拖入 `Applications`** 即可安装。
- **Windows 10 21H2+ / 11**：运行 `Kacha-Setup-x64.exe`，默认安装到当前用户目录，支持标准卸载。

### macOS 首次权限引导（支持拖拽添加）
1. 首次使用点击工作台 **「开启屏幕录制权限」**，Kacha 会自动打开系统设置「录屏与系统录音」，同时在屏幕右侧弹出置顶 **`Kacha 授权助手`** 卡片；
2. 直接按住卡片里的 **`Kacha.app` 图标拖进系统设置列表** 并打开开关（若系统提示，退出并重开应用即可）；
3. 使用自动长截图时，按同样方式授予 **辅助功能** 权限（仅非沙盒桌面版 DMG 需要，普通截图无需此权限）。

> [!IMPORTANT]
> **隐私边界**：Kacha 不含任何统计遥测。截图、打码与 OCR 均在本地完成；AI 功能默认关闭且无需配置，只有在 AI 对话框主动点击 **「发送」** 时才会向你填写的接口发送内容，且禁止携带密钥跟随重定向。

---

## 技术架构

### 零拷贝展示、透明编辑、原生 1:1 合成管线

```mermaid
flowchart LR
    A["屏幕捕获<br/>macOS ScreenCaptureKit<br/>Windows DXGI / WGC"] -->|"GPU 纹理零拷贝"| B["FlutterTexture<br/>单引擎跨屏编辑窗"]
    B -->|"仅传 11×11 像素块"| C["原生像素采样<br/>放大镜 & HEX 取色"]
    B -->|"透明矢量标注 PNG + 打码坐标"| D["原生 1:1 物理像素合成<br/>CoreImage / Direct2D"]
    D --> E["剪贴板 / PNG 文件<br/>原地贴图 / 离线 OCR / AI"]
```

### 双端原生能力映射

| 子系统 | macOS 15+（Swift） | Windows 10/11（C++20） |
| --- | --- | --- |
| **单帧截图** | `SCScreenshotManager` → `CVPixelBuffer` | DXGI Desktop Duplication → `ID3D11Texture2D` |
| **区块识别** | `CGWindowList` + Vision 矩形/文本异步检测 | `EnumWindows` / DWM + 图像边界 + WinRT OCR |
| **隐私滤镜与合成** | CoreImage 扩边上下文滤波 + CoreGraphics 1:1 合成 | CPU 上下文多遍滤波 + WIC / GDI+ 合成 |
| **自动长截图** | 穿透细边框 + `SCStream` + 共享 C++ 增量拼接 | 穿透边框 + WGC + 共享 C++ 增量拼接 |
| **区域录屏 & GIF** | `SCRecordingOutput`（H.264 + 系统音/麦）+ 流式 GIF | WGC + Media Foundation + WASAPI + 流式 GIF |
| **离线 OCR** | Swift Vision `RecognizeTextRequest` | WinRT `Windows.Media.Ocr.OcrEngine` |
| **贴图 / 热键 / 凭据** | 无边框 `NSPanel` / Carbon HotKey / Keychain | `WS_EX_TOPMOST` / Win32 `RegisterHotKey` / CredMan |

### 工程结构

```text
apps/kacha/                   Flutter 桌面界面、macOS / Windows 宿主工程
packages/annotation_engine/   矢量标注绘制、命中检测、快照撤销栈与 Retina 离屏渲染
packages/native_capture_kit/  Pigeon 跨端契约、Swift / C++ 后端、共享长图拼接与 GIF 编码器
scripts/                      macOS 可视化拖拽 DMG 与 Windows 安装包脚本、原生回归测试
tests/                        共享 C++ 算法测试与 macOS 原生测试
.github/workflows/ci.yml      macOS 15 & Windows 双端编译、测试与打包 CI
```

---

## 本地开发与构建

### 环境要求
- **Flutter 3.44.0 / Dart 3.12+**
- **macOS**：macOS 15+、Xcode
- **Windows**：Visual Studio C++ desktop workload（C++20 / Windows SDK）、Inno Setup 6（仅打包需要）

### 启动热重载开发

```sh
flutter pub get
cd apps/kacha
flutter run -d macos    # Windows 使用 flutter run -d windows
```

运行后在终端按 `r` 即可毫秒级热重载，按 `R` 热重启。

<details>
<summary><b>macOS 开发期免反复重新授权配置（强烈推荐）</b></summary>

1. **在终端里执行 `flutter run -d macos` 时**：  
   macOS TCC 会把责任进程归属到启动它的终端（如 `Terminal.app`）。在 **系统设置 → 隐私与安全性 → 录屏与系统录音** 中为 **终端（`Terminal.app`）** 勾选一次权限并重启终端，之后终端热更新开发永久免掉权。

2. **独立运行 `.app` 或反复打包桌面版时保持权限继承**：  
   默认 Ad-hoc 签名（`-`）每次重编都会改变二进制哈希。可在本地钥匙串创建一把免费自签名代码签名证书：
   - 打开 **钥匙串访问 → 证书助理 → 创建证书**，名称填写 **`Kacha Dev`**，证书类型选 **代码签名**；
   - 双击刚创建的 `Kacha Dev`，展开 **信任**，将 **代码签名** 设为 **始终信任**；
   - 创建 `apps/kacha/macos/Runner/Configs/LocalSigning.xcconfig`（已被 `.gitignore` 忽略，不影响 CI）：
     ```xcconfig
     CODE_SIGN_IDENTITY = Kacha Dev
     CODE_SIGN_STYLE = Manual
     ```
   - 之后无论是 `flutter build macos` 还是 `bash scripts/build_macos_desktop.sh`，都会自动使用 `Kacha Dev` 稳定签名，授权一次即可跨重编继承。

</details>

<details>
<summary><b>打包安装包（macOS 可视化拖拽 DMG / Windows Setup）</b></summary>

```sh
# macOS：构建支持自动滚动的桌面版与可视化拖拽安装 DMG（输出到 dist/）
bash scripts/build_macos_desktop.sh

# 可选：配置正式签名与公证环境变量
# DEVELOPER_ID_APPLICATION="Developer ID Application: ..." NOTARY_PROFILE="..." bash scripts/build_macos_desktop.sh

# Windows：先构建 Release，再打包安装程序
cd apps/kacha && flutter build windows --release
cd ../.. && powershell -File scripts/package_windows.ps1
```

</details>

<details>
<summary><b>全量本地校验与测试命令（与 CI 一致）</b></summary>

```sh
# 1. 重新生成并校对 Pigeon 三端桥接代码
dart run pigeon --input packages/native_capture_kit/pigeons/capture_api.dart

# 2. 静态分析、格式检查与全部 Dart / Widget 测试
flutter analyze
dart format --output=none --set-exit-if-changed apps/kacha/lib apps/kacha/test packages/annotation_engine packages/native_capture_kit/pigeons
flutter test packages/annotation_engine/test apps/kacha/test

# 3. 共享 C++ 算法测试
cmake -S tests -B build/native-tests
cmake --build build/native-tests --config Release
ctest --test-dir build/native-tests -C Release --output-on-failure

# 4. macOS 原生回归测试
bash scripts/test_macos_regions.sh
bash scripts/test_macos_live.sh
bash scripts/test_automatic_scroll.sh
```

</details>

---

## 文档与当前状态

- 详细设计、功能矩阵与实机验证记录见：[架构与待办](docs/architecture.md) · [实施状态](docs/implementation-status.md) · [验收清单](docs/acceptance.md) · [原始需求](docs/original-requirements.txt)。
- **已知边界**：进程内截图历史仅保留最近 8 条；长截图上限 `30,000 px` / `3,200 万` 像素；GIF 最长 900 帧 / 60 秒 / 128 MB（RGB332 量化）；Windows 捕获与音频硬件矩阵尚待实机验收；正式 Developer ID 签名、公证与商店提审尚未完成。
- 本仓库暂未授予开源许可。
