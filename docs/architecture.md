# 架构与路线

## 当前技术边界

Flutter 负责 UI、逻辑坐标和透明矢量标注；Swift 持有原始帧、读取像素、裁剪、PNG 合成、剪贴板及系统窗口。截图原始像素不通过平台通道；取色仅传 11×11 RGBA 数据。原生导出使用缓存帧的真实比例，并检查标注层尺寸。

`startCaptureSession` 返回显式 `sessionId`、活动显示器及快照列表，修正原始 IDL 无法获取 sessionId 的问题。所有后续读写验证 sessionId，结束后注销纹理。只在所有屏幕成功捕获后显示遮罩；任意捕获失败恢复主窗。屏幕拓扑变化释放会话。保存对话框取消返回 null，继续编辑。

当前捕获按屏顺序执行，静态背景需要原生 CGImage；没有宣称完全零拷贝或 100ms 延迟。截图纹理的呈现避免了 Dart 原图复制，但 CGImage/合成需要原生像素内存。高分辨率多屏峰值内存须实机测量。

Pigeon 只发布当前已实现的首版 API；录屏、长截图、书签等在对应实现落地时扩展，不将未实现方法暴露为可用功能。Windows 返回明确的 capabilities=false，生成的 C++ 契约仍参与 CI。

## 平台版本修正

macOS 部署目标 15.0。Windows 10 21H2 是 Build **19044**；Build **20348** 是 Windows Server 2022，二者不能视为同一基线。截图可规划 Windows 10 21H2+；Windows 录屏的 WGC 无边框能力须在运行时检测，不可仅凭“Windows 10”版本字符串判断。Windows 11 为推荐验证平台。

来源：[Microsoft INF platform version mapping](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/inf-manufacturer-section)、[Apple SCScreenshotManager](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)。

## 后续里程碑（未完成）

- M0 验收：双端 CI 跑通；签名安装后的权限生命周期；多显示器实测；热键冲突的界面提示与可配置按键；100ms 目标与内存基准。
- M1：Windows DXGI / D3D11 捕获与导出、热键托盘；窗口吸边；可移动 / 调整选区；马赛克、文字标注；Security-Scoped Bookmark 自动保存。
- M2：Windows OCR / 贴图；macOS SCRecordingOutput + microphone；Windows WGC / MF / WASAPI；宽松许可 GIF 编码器；Pin 右键操作。
- M3：事件穿透边框与滚动拼接；BYOK AI；SMAppService；安装包、代码签名、公证和商店审查。

所有原始性能目标（100ms 呼出、OCR 500ms、贴图 15MB、录屏同步等）都属于尚待实机验证的验收标准，不是当前成果描述。保留原始附件作为来源，不承诺其兼容性与合规结论。
