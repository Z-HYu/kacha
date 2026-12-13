# Kacha · 咔嚓

轻巧、离线优先的跨平台桌面截图、标注、贴图、长截图与录屏工具。  
采用 **Flutter 桌面界面 + 原生屏幕捕获管线**，面向 **macOS 15+** 与 **Windows 10/11**。

---

## 核心特性

### 截图与选区
- **零拷贝原生抓屏**：macOS 使用 `ScreenCaptureKit` → `CVPixelBuffer` → `FlutterTexture`，Windows 使用 DXGI Desktop Duplication，原图不经过 Dart 通道；支持多显示器冻结背景与框选前跨屏自动迁移。
- **自动区块识别**：本机异步识别窗口、矩形卡片与文字段落；悬停高亮并显示微标签，支持 `Tab` / `Shift+Tab` 切换嵌套层级，也随时可自由拖拽框选。
- **分阶段精简工具栏**：未选区时底部仅展示模式胶囊（`区域截图`、`长截图`、`录屏`、`GIF`），确认选区后再展开标注与导出工具，并自动避让屏幕边缘。
- **8 方向选区调整 & 取色放大镜**：框选后默认处于自由移动态（拖内部移动选区、拖 4 角或 4 边缩放选区，动态光标反馈）；未选区时跟随 11×11 像素放大镜，按 `C` 键直接复制当前 HEX 色值。

### 标注与二次编辑
- **丰富标注工具**：方框、箭头、画笔、**原位文本框**、原生像素级**马赛克**与**柔和毛玻璃模糊**；提供 6 种高对比度颜色与 3 档粗细/强度（联动画笔线宽、文字字号、模糊半径与马赛克颗粒度）。
- **原位文本标注**：点击画面直接插入透明输入框，实时联动颜色与字号，支持多行回车、左侧手柄拖动位置、`⌘+Enter` 或点击空白处提交。
- **已落画标注二次编辑**：
  - 支持点击选中任意已落画的方框、箭头、画笔、文字或模糊/马赛克块，直接**拖拽移动**、切换颜色/强度、或按 `Delete` / `Backspace` 单独删除；
  - 选中文字或双击文字可**原地二次改字**，在文字工具下也能直接按住已有文字拖动位置；
  - 基于不可变快照历史，所有绘制、移动、修改、删除均支持完整 `⌘Z` / `⌘⇧Z` 撤销重做。
- **Retina 无损合成导出**：矢量标注层在离屏透明画布按物理像素渲染，由原生层与原图及硬件隐私滤镜 1:1 合成。

### 自动长截图与区域录屏
- **自动长截图直进编辑**：
  - 框选垂直滚动内容后由 Kacha 自动发送滚动事件并增量拼接，到达底部自动停止；
  - 采集过程采用无标题栏紧凑悬浮工具栏，**缩放实时预览停靠在工具栏下方右侧**；
  - 拼接完成后**不弹保存框，直接进入可滚动标注编辑器**，默认全选整图，与普通截图一致支持画笔、文字、打码、复制、贴图、OCR、询问 AI 与保存。
- **区域录屏（MP4 / MOV / GIF）**：
  - macOS 使用 `SCRecordingOutput` 原生直出 MP4/MOV，Windows 使用 WGC + Media Foundation + WASAPI；
  - 工具栏内联记忆系统音、麦克风、30/60fps 与封装格式选项，无需每次弹窗重选；
  - GIF 直接流式按真实时间戳编码（长边 640px、15fps、最长 60 秒）；录制中再次按全局快捷键可直接结束。

### 置顶贴图、离线 OCR 与自带密钥 AI
- **无边框原地贴图（Pin）**：按选区原位无缝弹出无边框置顶窗，支持拖拽、鼠标滚轮缩放（`0.25×`–`4×`）、双击或 `Esc` 关闭；右键支持复制、保存图片、提取文字、自动全选重新标注、询问 AI、重置大小。
- **本地离线 OCR**：macOS Swift Vision / Windows WinRT 离线中英识别，全部在本机完成。
- **自带密钥 AI（可选）**：支持配置任意 OpenAI 兼容远端 `HTTPS` 接口或本机 `http://localhost` 服务（如 Ollama / LM Studio）；API Key 存于系统 Keychain / Windows 凭据管理器；OCR 预览后由用户主动点击“发送”才传输，纯图无文字时自动勾选发图。

### 工作台、设置与权限体验
- **自定义录制全局快捷键**：设置页支持点击录制任意合法组合键（支持 `A–Z`、`0–9`、符号、`Space` + 修饰键及 `F1–F12`），独占注册检测冲突，常规设置修改即生效。
- **智能自动保存**：开启自动保存目录（macOS 使用安全作用域书签）后，复制截图与完成录屏会自动备份；按 `⌘S` 始终独立弹出另存为对话框。
- **可交互历史卡片**：工作台“本次截图”支持点击直接重编辑，以及复制、贴图、在文件夹中显示和移除。
- **macOS 拖拽授权助手**：开启录屏或辅助功能权限时，自动打开系统设置并弹出置顶 `Kacha 授权助手` 卡片，支持按住 `Kacha.app` 图标直接拖入系统设置列表完成授权。

---

## 常用快捷键

| 场景 | 快捷键 | 说明 |
| --- | --- | --- |
| 全局 | 默认 `⌘⇧A` / `Ctrl+Shift+A`（可自定义） | 后台直接截图；长截图/录屏进行中按下直接完成结束 |
| 选区前 | `Tab` / `Shift+Tab` | 在嵌套的自动识别区块间切换候选 |
| 选区前 | `C` | 复制放大镜中心像素的 HEX 色值 |
| 选区前 / 选区后 | `Enter` | 确认高亮候选区；已选区时执行主操作（默认复制） |
| 选区后 | `⌘C` / `⌘S` | 复制到剪贴板 / 另存为 PNG |
| 选区后 | `⌘Z` / `⌘⇧Z` | 撤销 / 重做（覆盖绘制、移动、改字、改样式、删除） |
| 选区后 | `Delete` / `Backspace` | 删除当前选中的已落画标注 |
| 原位文字输入 | `Enter` / `⌘+Enter` / `Esc` | 换行 / 提交文字 / 取消输入 |
| 选区 / 贴图 | `右键` / `Esc` | 选区右键取消当前选区；`Esc` 退出截图或关闭贴图 |

---

## 快速开始与开发调试

### 环境要求
- **Flutter 3.44.0 / Dart 3.12+**
- **macOS**：macOS 15.0+、Xcode
- **Windows**：Windows 10 21H2（19044）+、Visual Studio C++ desktop workload（C++20 / Windows SDK）

### 本地运行（支持热重载）

```sh
flutter pub get
cd apps/kacha
flutter run -d macos    # 或 flutter run -d windows
```

在终端运行 `flutter run` 时，修改 Dart UI 代码后按 `r` 即可热重载、`R` 热重启。

### macOS 开发期免反复授权指南

1. **从终端运行 `flutter run -d macos` 时**：  
   macOS TCC 会将责任进程（Responsible Process）归属到启动它的终端（如 `Terminal.app`）。只需在 **系统设置 → 隐私与安全性 → 录屏与系统录音** 中为 **终端（`Terminal.app`）** 勾选一次权限并重启终端，后续开发热更新或重编均不再掉权限。
2. **独立运行 `.app` / 打包测试时保持签名稳定**：  
   Ad-hoc 临时签名每次重编都会改变二进制哈希导致 TCC 要求重新授权。推荐在本机创建一次免费自签名代码签名证书：
   - 打开 **钥匙串访问 → 证书助理 → 创建证书**，名称填 `Kacha Dev`，类型选 **代码签名**，创建后双击该证书将 **信任 → 代码签名** 设为 **始终信任**；
   - 在本地创建 `apps/kacha/macos/Runner/Configs/LocalSigning.xcconfig`（已在 `.gitignore` 中忽略，不影响 CI）：
     ```xcconfig
     CODE_SIGN_IDENTITY = Kacha Dev
     CODE_SIGN_STYLE = Manual
     ```
   - 之后无论是 Xcode / `flutter build macos` 还是 `bash scripts/build_macos_desktop.sh`，都会自动使用 `Kacha Dev` 稳定签名，授权一次即可跨重编永久继承。

---

## 安装包构建

```sh
# macOS：构建支持自动滚动的非沙盒桌面版与可视化拖拽安装 DMG
bash scripts/build_macos_desktop.sh

# Windows：先构建 Release，再使用 Inno Setup 6 生成安装程序
cd apps/kacha && flutter build windows --release
cd ../.. && powershell -File scripts/package_windows.ps1
```

- **macOS DMG**：输出到 `dist/Kacha-dev.dmg`（配置 `DEVELOPER_ID_APPLICATION` 后输出签名版 `dist/Kacha.dmg`；配置 `NOTARY_PROFILE` 自动提交公证并装订票据）。内置 `@2x` 引导背景图与精确定位的 `Kacha.app → Applications` 拖拽安装窗口。
- **Windows**：生成 `dist/Kacha-Setup-x64.exe`，默认安装到当前用户目录并提供卸载入口。

---

## 工程结构与质量校验

```text
apps/kacha/                   Flutter 桌面 UI、macOS / Windows 宿主
packages/annotation_engine/   矢量标注、命中检测、快照历史与 Retina 透明层导出
packages/native_capture_kit/  Pigeon 跨端 IDL、Swift / C++ 后端、共享长图拼接与 GIF 核心
scripts/                      双端打包脚本与原生回归测试脚本
tests/                        共享 C++ 算法测试与 macOS 原生测试
.github/workflows/ci.yml      macOS 15 & Windows 双端编译、测试与打包 CI
```

常用校验命令：

```sh
# 重新生成 Pigeon 三端桥接代码
dart run pigeon --input packages/native_capture_kit/pigeons/capture_api.dart

# 静态分析、格式检查与全部 Dart / Widget 测试
flutter analyze
dart format --output=none --set-exit-if-changed apps/kacha/lib apps/kacha/test packages/annotation_engine packages/native_capture_kit/pigeons
flutter test packages/annotation_engine/test apps/kacha/test

# 共享 C++ 核心测试与 macOS 原生测试
cmake -S tests -B build/native-tests && cmake --build build/native-tests --config Release && ctest --test-dir build/native-tests -C Release --output-on-failure
bash scripts/test_macos_regions.sh
bash scripts/test_macos_live.sh
bash scripts/test_automatic_scroll.sh
```

---

## 隐私、范围与验收说明

- **无遥测、本地优先**：截图、标注、马赛克/模糊与 OCR 全部在本机离线处理；仅在 AI 对话框中主动点击“发送”后才会请求用户配置的接口，不跟随携带密钥的重定向。
- **沙盒与桌面版差异**：默认 Flutter 构建保留 App Sandbox；自动长截图依赖 macOS 辅助功能发送滚动事件，请使用 `scripts/build_macos_desktop.sh` 生成的非沙盒桌面版 DMG。
- **输出上限**：长截图支持最高 `30,000 px` / `3,200 万` 像素；GIF 最长 900 帧 / 60 秒 / 128 MB（RGB332 调色板）。进程内历史记录保留最近 8 条。
- 更多架构与实机验证记录见 [架构设计](docs/architecture.md)、[实施状态](docs/implementation-status.md) 与 [验收清单](docs/acceptance.md)。仓库暂未授予开源许可。
