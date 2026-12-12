# Kacha · 咔嚓

轻巧、离线优先的桌面截图工具。Flutter 编辑界面 + 原生屏幕捕获，目标平台为 macOS 15+ 和 Windows。

当前包含双端捕获、编辑、长截图和录屏实现。macOS 与 Windows 的 Release 构建及安装包生成已通过 CI；Windows 捕获和音频仍需 Windows 实机验收。发行签名、公证与商店上架尚未完成。

## 已实现

- macOS ScreenCaptureKit 单帧捕获 → CVPixelBuffer → FlutterTexture；原图不经过 Dart 通道。
- 区域框选、移动与缩放选区、矩形 / 箭头 / 画笔 / 文字、原生马赛克与模糊、颜色、撤销 / 重做；Retina 物理像素透明标注层合成。
- PNG 系统保存对话框、原生剪贴板、11×11 像素放大镜与 HEX 取色。
- 每屏冻结背景，唯一 Flutter 窗口在未选区时随鼠标迁移；框选后锁定显示器。
- 自动区块识别：悬停预选窗口、矩形卡片 / 图片边界和文字段落，点击确认；Tab / Shift+Tab 切换嵌套候选，保留自由拖动框选。Vision 在本机异步分析冻结画面，不申请辅助功能权限。
- 菜单栏常驻、全局 `⌘⇧A`（冲突时自动尝试 `⌃⌥A`，以界面提示为准）、Esc 取消、权限拒绝恢复、显示器配置变化中止会话。
- Swift Vision 离线中英 OCR、原生置顶贴图（可拖动、关闭）。
- 自动长截图：选择模式并框选后，向指定窗口发送滚动事件，等待拼接完成再继续；连续画面不变时结束，支持预览、提前保存与取消。macOS 桌面版需要辅助功能权限；macOS Chrome 实机自动滚动已导出 1420×6950 PNG，30 个区块经 OCR 核对连续且不重复。
- 区域录制 MP4（macOS 另支持 MOV），可选择系统音、麦克风和 30/60fps；GIF 直接流式编码。
- 设置：独占快捷键、自启、自动保存目录；macOS 使用安全作用域书签，API Key 保存于 Keychain / Windows 凭据管理器。
- 贴图右键：复制、OCR、重新标注、询问 AI、关闭。
- 自带密钥 AI：可配置 OpenAI 兼容 HTTPS 接口和模型，OCR 文字预览后主动发送，可选发送图片，支持流式回答和取消。
- Windows：DXGI 截图、WGC 连续捕获、Media Foundation MP4、WASAPI 音频、WinRT OCR、窗口/图像区块识别、托盘与贴图。
- Pigeon Dart / Swift / C++ 生成、双端 GitHub Actions 构建、DMG 与 Windows 安装包。

## 运行

需要 Flutter **3.44.0 / Dart 3.12**、macOS 15+ 和 Xcode；Windows 10 21H2（19044）以上，构建需要 Visual Studio C++ desktop workload 和 C++20 / Windows SDK。

```sh
flutter pub get
cd apps/kacha
flutter run -d macos
```

首次使用先点击应用内“开启屏幕录制权限”，在系统设置中允许当前 Kacha；如系统要求，退出并重新打开 Kacha。快捷键和截图按钮只静默检查权限，不会在未授权时反复弹出系统授权窗口。关闭主窗口后仍可从菜单栏打开，退出请使用菜单栏“退出 Kacha”。

快捷键采用独占注册检测冲突，当前实际按键显示在工作台和菜单栏菜单中。后台按快捷键先打开悬浮方式工具栏，选择区域截图、自动长截图、MP4、GIF 或 OCR 后再进入框选；完成或取消后返回原应用，不打开工作台。再次按快捷键关闭方式工具栏；权限不足时在工具栏提供授权入口，不自动弹出系统授权。点击工作台“开始截图”则在结束后返回工作台。

截图中：拖动框选，工具栏选择标注工具；`⌘C` / Enter 复制，`⌘S` 保存，`⌘Z` 撤销，`⌘⇧Z` 重做，Esc 退出。跨显示器选区暂不支持，框选前可移至另一块显示器。

自动选区：移动鼠标高亮候选，单击或 Enter 确认，再按 Enter 复制；Tab 向外切换候选，Shift+Tab 反向切换。优先选择较小的可见区块，窗口按前后遮挡顺序匹配；没有匹配时预选整屏。页面内部识别基于图像边界和文字布局，不读取网页 DOM，低对比度、复杂背景及不规则形状可能漏检，可直接拖动修正。确认后识别结果不会改动当前选区。

## 工程结构

```text
apps/kacha/                   Flutter 桌面 UI、macOS / Windows 宿主
packages/annotation_engine/   矢量绘制、历史与透明 PNG 输出
packages/native_capture_kit/  Pigeon IDL、Swift / C++ 后端、共享拼接与 GIF 核心
.github/workflows/ci.yml      双端编译与测试
```

```sh
dart run pigeon --input packages/native_capture_kit/pigeons/capture_api.dart
flutter analyze
flutter test packages/annotation_engine/test apps/kacha/test
bash scripts/test_macos_regions.sh
bash scripts/test_macos_live.sh
bash scripts/test_automatic_scroll.sh
cd apps/kacha && flutter build macos --release
```

## 范围与验证

详见 [架构与待办](docs/architecture.md) 和 [验收清单](docs/acceptance.md)。原始输入保存在 [需求附件](docs/original-requirements.txt)。

截图历史仅保留本次进程内最近 8 个引用；临时文件由系统临时目录管理，不作为永久档案。设置自动保存时需先选择目录。录制保存对话框取消后保留临时成品，可在工作台打开；点击录制控制栏“取消”会丢弃本次录制。

长截图面向垂直滚动：选择可滚动内容并排除固定工具栏，点击“开始自动长截图”，无需手动滚动。Kacha 等待上一段捕获后再滚动，连续三次没有新增内容时结束；目标窗口变化、拼接不可靠或超过三分钟时停止并保留已有内容。向上回滚不重复拼接，输出最多 30,000 像素高、3,200 万像素。GIF 最长 900 帧、长边 640 像素、15fps、最大 128MB，采用 RGB332 调色板，有色彩量化损失。Windows 保留系统录制边框，不自动申请隐藏边框的额外权限。

没有遥测。截图与 OCR 本地处理；只有在 AI 窗口点击“发送”后，文字或明确勾选的图片才会发往设置中的接口。默认不发送图片，不跟随携带密钥的重定向。使用第三方模型可能产生服务费用。

默认 Flutter 构建保留 App Sandbox。DMG 桌面版使用独立的非沙盒权限配置，支持需要辅助功能访问的自动滚动；沙盒构建不支持该功能。尚未完成开发者签名、公证、MAS 提审或性能指标验收。仓库未授予开源许可。

## 授权记录与开发构建

Release 使用 `com.kacha.kacha`，Debug 使用 `com.kacha.kacha.debug`，避免调试构建覆盖正式版的授权身份。请使用同一个 Release 路径启动应用，避免混用旧副本。

当前本地构建没有开发者签名证书，使用 ad-hoc 签名；重新构建后签名会变化，系统可能要求重新授权。分离 Debug 身份只减少冲突，并不能保证 ad-hoc 更新继承授权。若设置已开启而当前应用仍提示未授权，先退出 Kacha，在“隐私与安全性 → 录屏与系统录音”中关闭再开启 Kacha，然后重新打开当前 Release；仍不生效时，在设置中仅移除 Kacha 旧条目，用“+”添加当前 Release 应用并授权。不要清空其他应用的权限记录。

权限检查使用不弹窗的 `CGPreflightScreenCaptureAccess`；只有主动点击授权按钮才调用 `CGRequestScreenCaptureAccess`，同一进程最多请求一次。系统周期复审拒绝也会中止后续自动采集，直到用户主动处理授权。

## 安装包

```sh
# macOS，构建支持自动滚动的桌面版和 DMG
bash scripts/build_macos_desktop.sh
# Windows，先 flutter build windows --release，安装 Inno Setup 6
powershell -File scripts/package_windows.ps1
```

DMG 内包含 `Kacha.app` 和 `Applications` 文件夹入口，拖入即可安装。无证书时输出 `dist/Kacha-dev.dmg`，仅用于开发测试。配置 `DEVELOPER_ID_APPLICATION` 后脚本执行签名；再配置 `NOTARY_PROFILE` 则提交公证并装订票据。Windows 生成 `dist/Kacha-Setup-x64.exe`，默认安装到当前用户目录并提供卸载入口。
