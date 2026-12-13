import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';
import 'capture_editor.dart';
import 'settings_page.dart';
import 'ai_dialog.dart';
import 'tool_theme.dart';

const ink = Color(0xFF202726);
const accent = Color(0xFF277B62);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KachaApp());
}

class KachaApp extends StatelessWidget {
  const KachaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Kacha · 咔嚓',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF7F8F5),
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        surface: const Color(0xFFF7F8F5),
      ),
      fontFamily: Platform.isMacOS ? '.AppleSystemUIFont' : null,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      textTheme: const TextTheme(bodyMedium: TextStyle(color: ink)),
    ),
    home: const KachaHome(),
  );
}

class KachaHome extends StatefulWidget {
  const KachaHome({super.key});
  @override
  State<KachaHome> createState() => _KachaHomeState();
}

class _KachaHomeState extends State<KachaHome>
    with WidgetsBindingObserver
    implements CaptureFlutterApi {
  final api = CaptureHostApi();
  CaptureCapabilities? caps;
  CaptureSession? session;
  String? activeDisplay;
  String? error;
  bool busy = false;
  bool? permissionGranted;
  String captureAction = 'copy';
  String? liveMode;
  String liveMessage = '';
  int navIndex = 0;
  final List<String> recordings = [];
  bool captureFromHotkey = false;
  final List<String> recent = [];

  @override
  void initState() {
    super.initState();
    CaptureFlutterApi.setUp(this);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    try {
      final capabilities = await api.capabilities();
      final permission = await api.checkScreenCapturePermission();
      if (mounted) {
        setState(() {
          caps = capabilities;
          permissionGranted = permission == CapturePermission.granted;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = readableError(e));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && session == null) {
      _refreshPermission();
    }
  }

  Future<void> _refreshPermission() async {
    try {
      final status = await api.checkScreenCapturePermission();
      if (!mounted) return;
      setState(() {
        final granted = status == CapturePermission.granted;
        if (granted && permissionGranted == false) error = null;
        permissionGranted = granted;
      });
    } catch (e) {
      if (mounted) setState(() => error = readableError(e));
    }
  }

  Future<void> _openPermissionSettings({bool withDragHelper = true}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await api.openScreenCaptureSettings();
      if (withDragHelper && Platform.isMacOS) {
        try {
          await api.showPermissionDragHelper('screen');
        } catch (_) {
          // Optional helper on desktop macOS; settings pane is already open.
        }
      }
      await _refreshPermission();
    } catch (e) {
      if (mounted) setState(() => error = readableError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> start({String action = 'copy', bool fromHotkey = false}) async {
    if (busy ||
        session != null ||
        liveMode != null ||
        caps?.screenshot != true) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
      captureAction = action;
      captureFromHotkey = fromHotkey;
    });
    try {
      // Preflight is silent. Only the explicit permission button may prompt.
      final permission = await api.checkScreenCapturePermission();
      if (!mounted) return;
      if (permission != CapturePermission.granted) {
        setState(() {
          permissionGranted = false;
          error = '尚未获得屏幕录制权限。请点击“开启屏幕录制权限”，可拖拽应用图标直接添加到系统设置列表。';
        });
        return;
      }
      final result = await api.startCaptureSession(fromHotkey);
      if (mounted) {
        setState(() {
          session = result;
          activeDisplay = result.activeDisplayId;
          permissionGranted = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = readableError(e);
          if (e is PlatformException &&
              (e.code == 'capture-denied' || e.code == 'permission-required')) {
            permissionGranted = false;
          }
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openImageForEdit(String path) async {
    if (busy || session != null || liveMode != null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final value = await api.editImage(path);
      if (mounted) {
        setState(() {
          session = value;
          activeDisplay = value.activeDisplayId;
          captureAction = 'copy';
          captureFromHotkey = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = readableError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cancel() async {
    final current = session;
    if (current == null) return;
    try {
      await api.endCaptureSession(current.sessionId);
    } catch (e) {
      if (mounted) setState(() => error = readableError(e));
    } finally {
      if (mounted) {
        setState(() {
          session = null;
          activeDisplay = null;
        });
      }
    }
  }

  Future<void> completed(
    String path,
    String action,
    double scale,
    List<double>? pinBounds,
  ) async {
    final keepOverlayForDialog =
        captureFromHotkey && (action == 'ocr' || action == 'ai');
    if (!keepOverlayForDialog) await cancel();
    if (!mounted) return;
    setState(() {
      recent.remove(path);
      recent.insert(0, path);
      if (recent.length > 8) recent.removeLast();
    });
    try {
      if (action == 'pin') {
        await api.createPinWindow(path, scale, pinBounds);
      }
      if (!mounted) return;
      if (action == 'ai') {
        await showToolDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AiDialog(
            api: api,
            path: path,
            onOpenSettings: () {
              if (mounted) setState(() => navIndex = 1);
            },
          ),
        );
      } else if (action == 'ocr') {
        setState(() => busy = true);
        final text = await api.recognizeTextFromFile(path);
        if (!mounted) return;
        await showToolDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('识别到的文字'),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: SelectableText(
                  text.isEmpty ? '没有识别到文字，试试更清晰的区域。' : text,
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
              FilledButton(
                onPressed: text.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (context.mounted) Navigator.pop(context);
                      },
                child: const Text('复制文字'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = readableError(e));
    } finally {
      if (keepOverlayForDialog) await cancel();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void onLiveCaptureProgress(
    String mode,
    int height,
    double seconds,
    String message,
  ) {
    if (mounted) {
      setState(() {
        session = null;
        activeDisplay = null;
        liveMode = mode;
        liveMessage = message;
        busy = false;
      });
    }
  }

  @override
  void onLiveCaptureCompleted(String path, String mode) {
    if (!mounted) return;
    setState(() {
      session = null;
      activeDisplay = null;
      liveMode = null;
      busy = false;
      if (path.isNotEmpty) {
        if (mode == 'scroll') {
          recent.remove(path);
          recent.insert(0, path);
          if (recent.length > 8) recent.removeLast();
        } else {
          recordings.remove(path);
          recordings.insert(0, path);
          if (recordings.length > 8) recordings.removeLast();
        }
      }
    });
    // Scroll capture completes straight into the standard annotation/copy editor.
    if (mode == 'scroll' && path.isNotEmpty) {
      _openImageForEdit(path);
    }
  }

  @override
  void onPinAction(String path, String action) {
    if (busy || session != null || liveMode != null) return;
    if (action == 'edit') {
      _openImageForEdit(path);
    } else {
      completed(path, action, 1, null);
    }
  }

  @override
  void onGlobalHotkeyTriggered() {
    start(fromHotkey: true);
  }

  @override
  void onActiveDisplayChanged(String displayId) {
    if (mounted && session != null) setState(() => activeDisplay = displayId);
  }

  @override
  void onCaptureInterrupted(String reason) {
    if (mounted) {
      setState(() {
        session = null;
        activeDisplay = null;
        liveMode = null;
        busy = false;
        error = reason;
      });
    }
  }

  @override
  void dispose() {
    CaptureFlutterApi.setUp(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _navItem({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? const Color(0xFFE0E9DF) : Colors.transparent,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              icon,
              color: selected ? accent : const Color(0xFF6B746C),
              size: 19,
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                color: selected ? accent : ink,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (session case final current?) {
      final display = current.displays.firstWhere(
        (d) => d.displayId == activeDisplay,
        orElse: () => current.displays.first,
      );
      return Theme(
        data: ToolStyle.theme(context),
        child: CaptureEditor(
          key: ValueKey('${current.sessionId}:${display.displayId}'),
          api: api,
          session: current,
          display: display,
          initialAction: captureAction,
          caps: caps!,
          onCancel: cancel,
          onComplete: completed,
        ),
      );
    }
    // While the native window is repurposed as an overlay, never flash the
    // dashboard from its previous frame during a background capture.
    if (busy && captureFromHotkey) {
      return const ColoredBox(color: Colors.black);
    }
    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 206,
            decoration: const BoxDecoration(
              color: Color(0xFFF0F2ED),
              border: Border(right: BorderSide(color: Color(0xFFE4E7E0))),
            ),
            padding: const EdgeInsets.fromLTRB(20, 38, 18, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.center_focus_strong_rounded,
                        color: Colors.white,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'kacha',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  '留住每一个灵感',
                  style: TextStyle(
                    color: Color(0xFF7A837B),
                    fontSize: 11,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 36),
                _navItem(
                  icon: Icons.dashboard_outlined,
                  label: '工作台',
                  selected: navIndex == 0,
                  onTap: () => setState(() => navIndex = 0),
                ),
                if (caps?.settings == true) ...[
                  const SizedBox(height: 6),
                  _navItem(
                    icon: Icons.settings_outlined,
                    label: '设置',
                    selected: navIndex == 1,
                    onTap: () => setState(() => navIndex = 1),
                  ),
                ],
                const Spacer(),
                const Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: Color(0xFF7A837B),
                ),
                const SizedBox(height: 10),
                const Text(
                  '你的屏幕，只属于你',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                const Text(
                  '截图与文字识别均在本机处理',
                  style: TextStyle(fontSize: 10, color: Color(0xFF7A837B)),
                ),
                const SizedBox(height: 24),
                const Text(
                  'KACHA  /  v0.1.0',
                  style: TextStyle(
                    fontSize: 10,
                    color: Color(0xFF8E978D),
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: navIndex == 1 && caps?.settings == true
                ? SettingsView(api: api, onChanged: _load)
                : _buildDashboard(),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(38, 38, 38, 30),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              '工作台',
              style: TextStyle(fontSize: 13, color: Color(0xFF798276)),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFDDE3D9)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                Platform.isMacOS ? '●  macOS 原生捕获' : '●  Windows 原生捕获',
                style: const TextStyle(fontSize: 10, color: accent),
              ),
            ),
          ],
        ),
        const SizedBox(height: 30),
        const Text(
          '好想法，咔嚓一下。',
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.2,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '截取、标注、分享。把眼前的精彩留下来。',
          style: TextStyle(color: Color(0xFF788175), fontSize: 13),
        ),
        const SizedBox(height: 26),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: const Color(0xFFE7EEDF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFDCE5D3)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '随手一截，清晰如初',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 9),
                    const Text(
                      '自由框选屏幕区域，支持自动识别、原位文字标注与原生像素马赛克。',
                      style: TextStyle(fontSize: 12, color: Color(0xFF6C7B62)),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: !busy && caps?.screenshot == true
                          ? () => start()
                          : null,
                      icon: busy
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.add, size: 19),
                      label: Text(busy ? '正在处理…' : '开始截图'),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      Platform.isMacOS
                          ? (caps?.captureShortcut == null
                                ? '快捷键已被占用，可在左侧「设置」切换或使用菜单栏截图'
                                : '也可以按  ${caps!.captureShortcut}  随时唤起')
                          : '快捷键：${caps?.captureShortcut ?? '使用托盘截图'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF7C8872),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              const _CaptureIllustration(),
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEEE9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      error!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFA4482E),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    color: const Color(0xFFA4482E),
                    onPressed: () => setState(() => error = null),
                  ),
                ],
              ),
            ),
          ),
        if (permissionGranted == false && caps?.screenshot == true)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xFFDCE5D3)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '需要屏幕录制权限',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          Platform.isMacOS
                              ? '打开系统设置后，可直接拖动悬浮卡片中的 Kacha 图标到「录屏与系统录音」列表完成添加。授权后如系统提示，请重启应用。'
                              : '截屏需要屏幕录制权限。授权后，请按系统提示退出并重开本应用。',
                          style: TextStyle(
                            color: Colors.grey.shade700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (Platform.isMacOS)
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => api.revealCurrentApp(),
                      icon: const Icon(Icons.folder_open_outlined, size: 16),
                      label: const Text('在 Finder 显示'),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: busy ? null : _openPermissionSettings,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                    child: const Text('开启屏幕录制权限'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: _Feature(
                icon: Icons.text_fields_rounded,
                title: '提取文字',
                subtitle: '中英识别 · 本地完成',
                onTap: caps?.ocr == true && !busy
                    ? () => start(action: 'ocr')
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Feature(
                icon: Icons.push_pin_outlined,
                title: '置顶贴图',
                subtitle: '无边框悬浮 · 滚轮缩放',
                onTap: caps?.pin == true && !busy
                    ? () => start(action: 'pin')
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Feature(
                icon: Icons.auto_awesome_outlined,
                title: '截图询问 AI',
                subtitle: 'OCR 优先 · 明确确认再发',
                onTap: caps?.settings == true && !busy && liveMode == null
                    ? () => start(action: 'ai')
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (caps?.liveCapture == true)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: busy || liveMode != null
                    ? null
                    : () => start(action: 'scroll'),
                icon: const Icon(Icons.unfold_more),
                label: const Text('自动长截图'),
              ),
              OutlinedButton.icon(
                onPressed: busy || liveMode != null
                    ? null
                    : () => start(action: 'mp4'),
                icon: const Icon(Icons.videocam_outlined),
                label: const Text('录制 MP4'),
              ),
              if (Platform.isMacOS)
                OutlinedButton.icon(
                  onPressed: busy || liveMode != null
                      ? null
                      : () => start(action: 'mov'),
                  icon: const Icon(Icons.movie_outlined),
                  label: const Text('录制 MOV'),
                ),
              OutlinedButton.icon(
                onPressed: busy || liveMode != null
                    ? null
                    : () => start(action: 'gif'),
                icon: const Icon(Icons.gif_box_outlined),
                label: const Text('录制 GIF'),
              ),
            ],
          ),
        if (liveMode != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Card(
              child: ListTile(
                title: Text(liveMessage),
                trailing: TextButton(
                  onPressed: () => api.finishLiveCapture(false),
                  child: const Text('完成'),
                ),
              ),
            ),
          ),
        for (final path in recordings)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.movie_outlined),
            title: Text(path.split(Platform.pathSeparator).last),
            trailing: IconButton(
              tooltip: '在文件夹中显示',
              icon: const Icon(Icons.folder_open),
              onPressed: () => api.revealFile(path),
            ),
          ),
        const SizedBox(height: 26),
        Row(
          children: [
            const Text(
              '本次截图',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(width: 8),
            const Text(
              '点击卡片可重新标注',
              style: TextStyle(fontSize: 11, color: Color(0xFF8A9284)),
            ),
            const Spacer(),
            Text(
              '${recent.length} 个片段',
              style: const TextStyle(fontSize: 11, color: Color(0xFF8A9284)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (recent.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 25),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE1E5DC)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  color: Color(0xFFABB4A1),
                  size: 27,
                ),
                SizedBox(height: 10),
                Text(
                  '还没有截图，从一个灵感开始吧',
                  style: TextStyle(color: Color(0xFF939B8C), fontSize: 12),
                ),
              ],
            ),
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: recent
                .map(
                  (p) => _RecentCard(
                    path: p,
                    onEdit: () => _openImageForEdit(p),
                    onCopy: () => api.copyImageFile(p),
                    onPin: () => api.createPinWindow(p, 2, null),
                    onReveal: () => api.revealFile(p),
                    onRemove: () => setState(() => recent.remove(p)),
                  ),
                )
                .toList(),
          ),
      ],
    ),
  );
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.path,
    required this.onEdit,
    required this.onCopy,
    required this.onPin,
    required this.onReveal,
    required this.onRemove,
  });
  final String path;
  final VoidCallback onEdit, onCopy, onPin, onReveal, onRemove;

  @override
  Widget build(BuildContext context) => Container(
    width: 172,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE1E5DC)),
      borderRadius: BorderRadius.circular(11),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onEdit,
          child: SizedBox(
            width: 172,
            height: 102,
            child: Image.file(
              File(path),
              fit: BoxFit.contain,
              cacheWidth: 344,
              errorBuilder: (_, _, _) => const Center(
                child: Text('文件已移动', style: TextStyle(fontSize: 11)),
              ),
            ),
          ),
        ),
        Container(
          height: 30,
          decoration: const BoxDecoration(
            color: Color(0xFFF6F8F4),
            border: Border(top: BorderSide(color: Color(0xFFE8ECE4))),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _miniAction(Icons.edit_outlined, '重新标注', onEdit),
              _miniAction(Icons.copy_outlined, '复制', onCopy),
              _miniAction(Icons.push_pin_outlined, '贴图', onPin),
              _miniAction(Icons.folder_open_outlined, '显示文件', onReveal),
              _miniAction(Icons.close, '移除', onRemove),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _miniAction(IconData icon, String tooltip, VoidCallback onTap) =>
      Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, size: 14, color: const Color(0xFF5D685F)),
          ),
        ),
      );
}

String readableError(Object e) =>
    e is PlatformException ? (e.message ?? e.code) : e.toString();

class _Feature extends StatelessWidget {
  const _Feature({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(13),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE3E7DF)),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: onTap == null ? Colors.grey : accent, size: 22),
            const SizedBox(height: 14),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(color: Color(0xFF8A9284), fontSize: 10),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CaptureIllustration extends StatelessWidget {
  const _CaptureIllustration();
  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: -.07,
    child: Container(
      width: 145,
      height: 132,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF3),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x15273E1E),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFD5E3C6),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const Center(
            child: Icon(
              Icons.landscape_outlined,
              size: 74,
              color: Color(0xFF8EA77B),
            ),
          ),
          Positioned(
            left: 11,
            top: 11,
            right: 11,
            bottom: 11,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: accent, width: 1.5),
              ),
            ),
          ),
          const Positioned(
            right: 2,
            bottom: 0,
            child: Icon(Icons.near_me, color: accent, size: 28),
          ),
        ],
      ),
    ),
  );
}
