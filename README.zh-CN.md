<div align="center">

<img src="apps/kacha/assets/app_icon.png" width="76" height="76" alt="" />

# Kacha · 咔嚓

**把长网页截成一张图，圈出关键位置，直接粘贴到问题报告里。**

适用于 macOS 和 Windows，支持截图标注、置顶贴图、离线文字识别和区域录屏。

[English](README.md) · [安装试用](#installation) · [快捷键](#shortcuts) · [反馈问题](https://github.com/Z-HYu/kacha/issues/new?template=capture.yml) · [源码构建](#developers)

<img src="docs/screenshots/editor-zh.png" alt="咔嚓截图编辑器，用红框和箭头标出示例图中 286 毫秒的峰值" width="960" />

</div>

**用上图试一次。** 在 Mac 上按 `⇧⌘A`，Windows 上按 `Ctrl+Shift+A`，拖动框选图表。用箭头指出峰值，按 `Enter` 复制，就能粘贴到工单或聊天窗口。

觉得好用，可以在[仓库首页](https://github.com/Z-HYu/kacha)点 **Star** 收藏。想收到新版通知，选择 **Watch → Custom → Releases → Apply**，也可以[订阅版本动态](https://github.com/Z-HYu/kacha/releases.atom)。

<a id="installation"></a>

## 安装试用

[![桌面端构建](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml/badge.svg)](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml)

咔嚓还在开发中。可在 [Releases](https://github.com/Z-HYu/kacha/releases) 查看已发布版本。若暂无发布版，可[从源码构建](#developers)，或登录 GitHub，在[桌面端构建记录](https://github.com/Z-HYu/kacha/actions/workflows/ci.yml?branch=main)中打开最近一次成功的 **main** 构建，从 **Artifacts** 下载对应压缩包并解压。

| 系统 | 测试包 | 首次启动 |
| --- | --- | --- |
| macOS 15 及以上 | `kacha-macOS` → `dist/Kacha-dev.dmg` | 把咔嚓拖入「应用程序」。在工作台点击「开启屏幕录制权限」，按系统提示完成授权。 |
| Windows 10（内部版本 19044 起）或 11，x64 | `kacha-Windows` → `dist/Kacha-Setup-x64.exe` | 按提示为当前用户安装，从开始菜单打开咔嚓。 |

开发构建可能触发系统安全提示。macOS 测试包尚未公证，Windows 已通过自动构建，仍待实机验收。详见[验证记录与已知限制](docs/implementation-status.md)。

<a id="features"></a>

## 三个常用场景

- **截一整页教程。** 在工作台点「自动长截图」，框选可滚动的正文，避开浏览器工具栏，按 `Enter` 开始。拼接完成后直接标注、复制。在 Mac 上自动滚动需要桌面版和辅助功能权限。
- **对照设计稿改界面。** 把局部截图置顶，滚轮缩放，双击关闭。遇到无法选中的中英文，点「提取文字」即可在本机识别。
- **录下偶发问题。** 框选区域录制 GIF 或 MP4，macOS 还支持 MOV。录制视频时可以按需开启系统声音和麦克风。

**标注画错了也能改。** 单击方框或箭头可移动、换色，双击文字可重新编辑。支持模糊和马赛克，涉及敏感信息时建议直接裁掉相应区域。

截图和文字识别无需登录、无需联网。AI 默认关闭，配置后只有点击「发送」才会把所选文字或图片提交到指定服务。可选用兼容 OpenAI 的 HTTPS 接口，也可以连接本机 Ollama。

<a id="shortcuts"></a>

## 快捷键

| 操作 | macOS | Windows |
| --- | --- | --- |
| 开始截图，或结束长截图和录屏 | `⇧⌘A` | `Ctrl+Shift+A` |
| 选区前切换识别层级 | `Tab` / `Shift+Tab` | `Tab` / `Shift+Tab` |
| 选区前复制像素色值 | `C` | `C` |
| 复制截图 / 另存 PNG | `⌘C` / `⌘S` | `Ctrl+C` / `Ctrl+S` |
| 撤销 / 重做 | `⌘Z` / `⇧⌘Z` | `Ctrl+Z` / `Ctrl+Shift+Z` |
| 删除选中标注 / 取消 | `Delete` / `Esc` | `Delete` / `Esc` |

快捷键冲突时，可在「设置 → 全局截图快捷键」重新录制。

<a id="screenshots"></a>

<details>
<summary>查看工作台与设置界面</summary>

![咔嚓工作台中的截图、文字识别、贴图和录屏入口](docs/screenshots/workspace.png)

![全局快捷键、语言、保存目录和可选 AI 设置](docs/screenshots/settings.png)

</details>

<a id="developers"></a>

## 🛠️ 开发者

Kacha 基于 **Flutter 3.44** 搭配原生 **Swift**（macOS 15+）与 **C++20**（Windows）捕获插件构建。原生捕获、纹理渲染和内存使用说明请参阅 [docs/architecture.md](docs/architecture.md)。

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
