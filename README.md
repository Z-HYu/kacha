# Kacha · 咔嚓

轻巧、离线优先的桌面截图工具。Flutter 编辑界面 + 原生屏幕捕获，目标平台为 macOS 15+ 和 Windows。

**当前是 macOS 可运行首版，不是附件 M0–M3 全量交付。Windows 目前只有可编译宿主、Pigeon 契约与能力检测，截图按钮禁用。**

## 已实现

- macOS ScreenCaptureKit 单帧捕获 → CVPixelBuffer → FlutterTexture；原图不经过 Dart 通道。
- 区域框选、矩形 / 箭头 / 画笔、颜色、撤销 / 重做；Retina 物理像素透明标注层合成。
- PNG 系统保存对话框、原生剪贴板、11×11 像素放大镜与 HEX 取色。
- 每屏冻结背景，唯一 Flutter 窗口在未选区时随鼠标迁移；框选后锁定显示器。
- 菜单栏常驻、全局 `⌘⇧A`（冲突时自动尝试 `⌃⌥A`，以界面提示为准）、Esc 取消、权限拒绝恢复、显示器配置变化中止会话。
- Swift Vision 离线中英 OCR、原生置顶贴图（可拖动、关闭）。
- Melos / Dart workspace、Pigeon Dart / Swift / C++ 生成与双端 GitHub Actions 构建。

## 运行

需要 Flutter **3.44.0 / Dart 3.12**、macOS 15+ 和 Xcode；Windows 构建需要 Visual Studio C++ desktop workload。

```sh
flutter pub get
cd apps/kacha
flutter run -d macos
```

首次截图按系统提示授权“屏幕与系统音频录制”；如系统要求，退出并重新打开 Kacha。关闭主窗口后仍可从菜单栏打开，退出请使用菜单栏“退出 Kacha”。

截图中：拖动框选，工具栏选择标注工具；`⌘C` / Enter 复制，`⌘S` 保存，`⌘Z` 撤销，`⌘⇧Z` 重做，Esc 退出。跨显示器选区暂不支持，框选前可移至另一块显示器。

## 工程结构

```text
apps/kacha/                   Flutter 桌面 UI、macOS / Windows 宿主
packages/annotation_engine/   矢量绘制、历史与透明 PNG 输出
packages/native_capture_kit/  Pigeon IDL、Swift 后端、Windows 能力接口
.github/workflows/ci.yml      双端编译与测试
```

```sh
dart run pigeon --input packages/native_capture_kit/pigeons/capture_api.dart
flutter analyze
flutter test packages/annotation_engine/test apps/kacha/test
cd apps/kacha && flutter build macos --release
```

## 范围与验证

详见 [架构与待办](docs/architecture.md) 和 [验收清单](docs/acceptance.md)。原始输入保存在 [需求附件](docs/original-requirements.txt)。

截图历史仅保留本次进程内最近 8 个引用；临时导出存于应用沙盒临时目录，保存到用户目录需显式选择。没有上传、遥测、账户或外部 AI 请求。当前未实现录屏、GIF、长截图、AI、开机启动、自动保存书签、马赛克、文字标注、窗口吸附、Windows 捕获。

App Sandbox 已启用，尚未完成开发者签名、公证、MAS 提审或性能指标验收。仓库未授予开源许可。
