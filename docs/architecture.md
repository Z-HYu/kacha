# 架构与路线

## 当前技术边界

Flutter 负责 UI、逻辑坐标和透明矢量标注；Swift 持有原始帧、读取像素、裁剪、PNG 合成、剪贴板及系统窗口。截图原始像素不通过平台通道；取色仅传 11×11 RGBA 数据。原生导出使用缓存帧的真实比例，并检查标注层尺寸。

`startCaptureSession` 返回显式 `sessionId`、活动显示器及快照列表，修正原始 IDL 无法获取 sessionId 的问题。所有后续读写验证 sessionId，结束后注销纹理。只在所有屏幕成功捕获后显示遮罩；任意捕获失败恢复主窗。屏幕拓扑变化释放会话。保存对话框取消返回 null，继续编辑。

当前捕获按屏顺序执行，静态背景需要原生 CGImage；没有宣称完全零拷贝或 100ms 延迟。截图纹理的呈现避免了 Dart 原图复制，但 CGImage/合成需要原生像素内存。高分辨率多屏峰值内存须实机测量。

Pigeon 已扩展连续捕获、滤镜预览、设置、密钥和贴图事件。双端返回各自能力；大图留在原生侧，仅返回纹理或文件路径。Windows 使用 DXGI staging 读取 BGRA，再由 Flutter PixelBufferTexture 呈现，并非 GPU 纹理全程零拷贝。

## 自动区块选区

捕获遮罩建立前读取 Quartz 可见窗口列表，按从前到后的顺序裁剪到各显示器，作为即时窗口候选。`DisplaySnapshot.regions` 与 `detectCaptureRegions` 只传显示器局部、左上角原点的逻辑矩形及类型，不传窗口标题、识别文本或原图。

编辑器显示后，串行后台队列对冻结图像执行 Vision 矩形 / 文字区域检测；输入最长边限制为 2048 像素，矩形最多 48 个、文字组最多 120 个。文字按相邻行间距和左对齐合并，结果缓存到当前会话；跨屏重复请求合并，结束时取消识别并丢弃过期结果。失败仍可用窗口吸附与手动框选。

Flutter 按鼠标位置筛选最前方窗口内的区块，按面积从小到大预选，Tab 切换候选，点击确认后锁定显示器。自动矩形沿用原有 Retina 像素对齐和原生导出路径。算法是几何候选检测，不保证识别所有语义组件或不规则区域。

原生 API：[Apple Vision 矩形检测](https://developer.apple.com/documentation/vision/vndetectrectanglesrequest)、[文字区域检测](https://developer.apple.com/documentation/vision/vndetecttextrectanglesrequest)。

## 平台版本修正

macOS 部署目标 15.0。Windows 10 21H2 是 Build **19044**；Build **20348** 是 Windows Server 2022，二者不能视为同一基线。截图可规划 Windows 10 21H2+；Windows 录屏的 WGC 无边框能力须在运行时检测，不可仅凭“Windows 10”版本字符串判断。Windows 11 为推荐验证平台。

来源：[Microsoft INF platform version mapping](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/inf-manufacturer-section)、[Apple SCScreenshotManager](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)。

## 连续采集与设置

macOS 用 SCStream 配合 SCRecordingOutput 写 MP4/MOV；系统音与麦克风均由 SCStreamConfiguration 显式选择。Windows 用 WGC、Media Foundation H.264/AAC 和 WASAPI；音频按 QPC 时间映射到首视频帧，并在原生侧混音。设备移除、保存失败与显示器变化会恢复可用界面。

长截图用降采样灰度图估计垂直偏移，再按原始物理像素追加新条带。重复/反向帧不追加；无法可靠匹配的帧不前移参考。macOS 条带暂存磁盘，Windows 保存有上限的 BGRA 拼接结果。最终最大 3,200 万像素，不承诺低于 15MB 内存。

GIF 为仓库自写 RGB332 + LZW 流式编码，无 gifski/AGPL 依赖；当前不支持高质量自适应调色板。Swift 与共享 C++ 算法都有原生回归测试。

macOS 自动保存目录采用 Security-Scoped Bookmark，访问结束释放作用域；开机启动用 SMAppService。Windows 偏好位于当前用户注册表，自启用 HKCU Run。密钥只进入系统凭据存储；Dart 仅在用户发送时读取并用于指定 HTTPS 请求。

## 尚待外部条件的验收

Developer ID / Windows 发行签名、公证、MAS 提审需要发行者证书和账户。Windows GUI、麦克风与混音、多屏/混合 DPI、硬件拔插、长时间内存、100ms 呼出和 OCR 500ms 指标需要对应实机测试。CI 成功不能替代这些结果。Windows 录屏保留系统边框；不把隐藏边框权限当作已获授权。

## 快捷键截图与自动滚动

热键通过 Flutter 反向通道直接进入后台捕获，不唤起工作台。长截图先冻结选区，再关闭遮罩并激活目标窗口。macOS 向选定 PID / 窗口发送限幅滚轮事件，Windows 在选区坐标注入滚轮事件（Chrome 会忽略单纯 PostMessage 的 WM_MOUSEWHEEL），滚动期间指针停在选区内，避免异步滚轮落到旧位置。每次等待采集与拼接稳定后继续；Chrome 平滑滚动期间的短暂重叠失败会继续等待，不立即结束。连续多次没有新增高度视作结束，失焦、目标遮挡或时间上限会停止。

macOS 自动滚动依赖辅助功能访问，因此 DMG 桌面版使用 `Desktop.entitlements`，默认 Release 沙盒产物另行保留。首次使用自动长截图时明确说明并由用户点击进入授权；普通截图、OCR 和视觉区块识别不依赖辅助功能权限。
