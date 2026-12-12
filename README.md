# Kacha · 咔嚓

轻巧、离线优先的桌面截图工具。Flutter 编辑界面 + 原生屏幕捕获，目标平台为 macOS 15+ 和 Windows。

**当前是 macOS 可运行首版，不是附件 M0–M3 全量交付。Windows 目前只有可编译宿主、Pigeon 契约与能力检测，截图按钮禁用。**

## 已实现

- macOS ScreenCaptureKit 单帧捕获 → CVPixelBuffer → FlutterTexture；原图不经过 Dart 通道。
- 区域框选、矩形 / 箭头 / 画笔、颜色、撤销 / 重做；Retina 物理像素透明标注层合成。
- PNG 系统保存对话框、原生剪贴板、11×11 像素放大镜与 HEX 取色。
- 每屏冻结背景，唯一 Flutter 窗口在未选区时随鼠标迁移；框选后锁定显示器。
- 自动区块识别：悬停预选窗口、矩形卡片 / 图片边界和文字段落，点击确认；Tab / Shift+Tab 切换嵌套候选，保留自由拖动框选。Vision 在本机异步分析冻结画面，不申请辅助功能权限。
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

首次使用先点击应用内“开启屏幕录制权限”，在系统设置中允许当前 Kacha；如系统要求，退出并重新打开 Kacha。快捷键和截图按钮只静默检查权限，不会在未授权时反复弹出系统授权窗口。关闭主窗口后仍可从菜单栏打开，退出请使用菜单栏“退出 Kacha”。

快捷键采用独占注册检测冲突，当前实际按键显示在工作台和菜单栏菜单中。后台按快捷键直接进入截图遮罩，完成或取消后返回原应用，不打开工作台；权限不足时只显示 3 秒提示，不切换焦点。点击工作台“开始截图”则在结束后返回工作台。

截图中：拖动框选，工具栏选择标注工具；`⌘C` / Enter 复制，`⌘S` 保存，`⌘Z` 撤销，`⌘⇧Z` 重做，Esc 退出。跨显示器选区暂不支持，框选前可移至另一块显示器。

自动选区：移动鼠标高亮候选，单击或 Enter 确认，再按 Enter 复制；Tab 向外切换候选，Shift+Tab 反向切换。优先选择较小的可见区块，窗口按前后遮挡顺序匹配；没有匹配时预选整屏。页面内部识别基于图像边界和文字布局，不读取网页 DOM，低对比度、复杂背景及不规则形状可能漏检，可直接拖动修正。确认后识别结果不会改动当前选区。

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
bash scripts/test_macos_regions.sh
cd apps/kacha && flutter build macos --release
```

## 范围与验证

详见 [架构与待办](docs/architecture.md) 和 [验收清单](docs/acceptance.md)。原始输入保存在 [需求附件](docs/original-requirements.txt)。

截图历史仅保留本次进程内最近 8 个引用；临时导出存于应用沙盒临时目录，保存到用户目录需显式选择。没有上传、遥测、账户或外部 AI 请求。当前未实现录屏、GIF、长截图、AI、开机启动、自动保存书签、马赛克、文字标注、窗口吸附、Windows 捕获。

App Sandbox 已启用，尚未完成开发者签名、公证、MAS 提审或性能指标验收。仓库未授予开源许可。

## 授权记录与开发构建

Release 使用 `com.kacha.kacha`，Debug 使用 `com.kacha.kacha.debug`，避免调试构建覆盖正式版的授权身份。请使用同一个 Release 路径启动应用，避免混用旧副本。

当前本地构建没有开发者签名证书，使用 ad-hoc 签名；重新构建后签名会变化，系统可能要求重新授权。分离 Debug 身份只减少冲突，并不能保证 ad-hoc 更新继承授权。若设置已开启而当前应用仍提示未授权，先退出 Kacha，在“隐私与安全性 → 录屏与系统录音”中关闭再开启 Kacha，然后重新打开当前 Release；仍不生效时，在设置中仅移除 Kacha 旧条目，用“+”添加当前 Release 应用并授权。不要清空其他应用的权限记录。

权限检查使用不弹窗的 `CGPreflightScreenCaptureAccess`；只有主动点击授权按钮才调用 `CGRequestScreenCaptureAccess`，同一进程最多请求一次。系统周期复审拒绝也会中止后续自动采集，直到用户主动处理授权。
