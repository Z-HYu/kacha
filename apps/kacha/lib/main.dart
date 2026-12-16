import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:native_capture_kit/native_capture_kit.dart';
import 'ai_dialog.dart';
import 'capture_editor.dart';
import 'l10n.dart';
import 'settings_page.dart';
import 'tool_theme.dart';

const ink = Color(0xFF202726);
const accent = Color(0xFF277B62);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KachaApp());
}

class KachaApp extends StatefulWidget {
  const KachaApp({super.key, this.initialLocale});
  final Locale? initialLocale;

  @override
  State<KachaApp> createState() => _KachaAppState();
}

class _KachaAppState extends State<KachaApp> {
  Locale? _locale;

  @override
  void initState() {
    super.initState();
    _locale = widget.initialLocale;
  }

  void _handleLanguageChanged(String code) {
    final next = localeFromPreference(code);
    if (_locale != next) {
      setState(() => _locale = next);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => AppStrings.of(context).appTitle,
    debugShowCheckedModeBanner: false,
    locale: _locale,
    supportedLocales: AppStrings.supportedLocales,
    localeResolutionCallback: resolveAppLocale,
    localizationsDelegates: const [
      AppStrings.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF7F8F5),
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        surface: const Color(0xFFF7F8F5),
      ),
      fontFamily: 'NotoSansSC',
      fontFamilyFallback: Platform.isMacOS
          ? const ['.AppleSystemUIFont', 'PingFang SC']
          : const ['Microsoft YaHei', 'Segoe UI'],
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: ink,
              iconColor: accent,
              iconSize: 17,
              overlayColor: const Color(0x12277B62),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              enabledMouseCursor: SystemMouseCursors.click,
              disabledMouseCursor: SystemMouseCursors.basic,
            ).copyWith(
              side: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.disabled)) {
                  return const BorderSide(color: Color(0xFFE9EDE7));
                }
                if (states.contains(WidgetState.hovered)) {
                  return const BorderSide(color: Color(0xFFBDD0C3));
                }
                return const BorderSide(color: Color(0xFFDFE5DC));
              }),
            ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      switchTheme: const SwitchThemeData(
        mouseCursor: WidgetStateMouseCursor.clickable,
      ),
      textTheme: const TextTheme(bodyMedium: TextStyle(color: ink)),
    ),
    home: KachaHome(
      onLanguageChanged: _handleLanguageChanged,
      overrideInitialLocale: widget.initialLocale != null,
    ),
  );
}

class KachaHome extends StatefulWidget {
  const KachaHome({
    super.key,
    this.onLanguageChanged,
    this.overrideInitialLocale = false,
  });
  final ValueChanged<String>? onLanguageChanged;
  final bool overrideInitialLocale;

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
      if (capabilities.settings == true && !widget.overrideInitialLocale) {
        try {
          final prefs =
              jsonDecode(await api.getPreferences()) as Map<String, dynamic>;
          final lang = prefs['language'] as String?;
          if (lang != null && mounted) {
            widget.onLanguageChanged?.call(lang);
          }
        } catch (_) {
          // Preferences may be unavailable in minimal test environments.
        }
      }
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
        final s = AppStrings.of(context);
        setState(() {
          permissionGranted = false;
          error = s.permissionMissingError;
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
          // Capture errors are displayed on the dashboard, not in settings.
          if (fromHotkey) navIndex = 0;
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
        final s = AppStrings.of(context);
        await showToolDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(s.ocrTitle),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: SelectableText(text.isEmpty ? s.ocrEmpty : text),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(s.close),
              ),
              FilledButton(
                onPressed: text.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (context.mounted) Navigator.pop(context);
                      },
                child: Text(s.copyText),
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
    required _NavGlyph glyph,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => _SidebarNavButton(
    glyph: glyph,
    label: label,
    selected: selected,
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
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
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1816221C),
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Image.asset(
                        'assets/app_icon.png',
                        width: 42,
                        height: 42,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, _, _) => Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.crop_free_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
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
                Text(
                  s.tagline,
                  style: const TextStyle(
                    color: Color(0xFF7A837B),
                    fontSize: 11,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 36),
                _navItem(
                  glyph: _NavGlyph.workspace,
                  label: s.navDashboard,
                  selected: navIndex == 0,
                  onTap: () => setState(() => navIndex = 0),
                ),
                if (caps?.settings == true) ...[
                  const SizedBox(height: 4),
                  _navItem(
                    glyph: _NavGlyph.settings,
                    label: s.navSettings,
                    selected: navIndex == 1,
                    onTap: () => setState(() => navIndex = 1),
                  ),
                ],
                const Spacer(),
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CustomPaint(
                    painter: _NavIconPainter(
                      glyph: _NavGlyph.shield,
                      color: Color(0xFF7A837B),
                      selected: false,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  s.privacyHeading,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  s.privacySubtitle,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF7A837B),
                  ),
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
                ? SettingsView(
                    api: api,
                    onChanged: _load,
                    onLanguageChanged: widget.onLanguageChanged,
                  )
                : _buildDashboard(s),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(AppStrings s) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(38, 38, 38, 30),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              s.navDashboard,
              style: const TextStyle(fontSize: 13, color: Color(0xFF798276)),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFDDE3D9)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                Platform.isMacOS ? s.nativeCaptureMac : s.nativeCaptureWin,
                style: const TextStyle(fontSize: 10, color: accent),
              ),
            ),
          ],
        ),
        const SizedBox(height: 30),
        Text(
          s.heroTitle,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.0,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          s.heroSubtitle,
          style: const TextStyle(color: Color(0xFF788175), fontSize: 13),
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
                    Text(
                      s.cardTitle,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      s.cardSubtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6C7B62),
                      ),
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
                      label: Text(busy ? s.processing : s.startCapture),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      Platform.isMacOS
                          ? s.shortcutHintMac(caps?.captureShortcut)
                          : s.shortcutHintWin(caps?.captureShortcut),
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
                        Text(
                          s.permissionCardTitle,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          Platform.isMacOS
                              ? s.permissionCardBodyMac
                              : s.permissionCardBodyOther,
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
                      label: Text(s.revealInFinder),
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
                    child: Text(s.grantScreenPermission),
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
                title: s.featureOcrTitle,
                subtitle: s.featureOcrSubtitle,
                onTap: caps?.ocr == true && !busy
                    ? () => start(action: 'ocr')
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Feature(
                icon: Icons.push_pin_outlined,
                title: s.featurePinTitle,
                subtitle: s.featurePinSubtitle,
                onTap: caps?.pin == true && !busy
                    ? () => start(action: 'pin')
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Feature(
                icon: Icons.auto_awesome_outlined,
                title: s.featureAiTitle,
                subtitle: s.featureAiSubtitle,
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
                label: Text(s.actionAutoScroll),
              ),
              OutlinedButton.icon(
                onPressed: busy || liveMode != null
                    ? null
                    : () => start(action: 'mp4'),
                icon: const Icon(Icons.videocam_outlined),
                label: Text(s.actionRecordMp4),
              ),
              if (Platform.isMacOS)
                OutlinedButton.icon(
                  onPressed: busy || liveMode != null
                      ? null
                      : () => start(action: 'mov'),
                  icon: const Icon(Icons.movie_outlined),
                  label: Text(s.actionRecordMov),
                ),
              OutlinedButton.icon(
                onPressed: busy || liveMode != null
                    ? null
                    : () => start(action: 'gif'),
                icon: const Icon(Icons.gif_box_outlined),
                label: Text(s.actionRecordGif),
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
                  child: Text(s.finishAction),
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
              tooltip: s.showInFolder,
              icon: const Icon(Icons.folder_open),
              onPressed: () => api.revealFile(path),
            ),
          ),
        const SizedBox(height: 26),
        Row(
          children: [
            Text(
              s.recentTitle,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(width: 8),
            Text(
              s.recentHint,
              style: const TextStyle(fontSize: 11, color: Color(0xFF8A9284)),
            ),
            const Spacer(),
            Text(
              s.recentCount(recent.length),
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
            child: Column(
              children: [
                const Icon(
                  Icons.photo_library_outlined,
                  color: Color(0xFFABB4A1),
                  size: 27,
                ),
                const SizedBox(height: 10),
                Text(
                  s.recentEmpty,
                  style: const TextStyle(
                    color: Color(0xFF939B8C),
                    fontSize: 12,
                  ),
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
                    strings: s,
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
    required this.strings,
    required this.onEdit,
    required this.onCopy,
    required this.onPin,
    required this.onReveal,
    required this.onRemove,
  });
  final String path;
  final AppStrings strings;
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
              errorBuilder: (_, _, _) => Center(
                child: Text(
                  strings.fileMoved,
                  style: const TextStyle(fontSize: 11),
                ),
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
              _miniAction(Icons.edit_outlined, strings.reannotate, onEdit),
              _miniAction(Icons.copy_outlined, strings.copy, onCopy),
              _miniAction(Icons.push_pin_outlined, strings.pin, onPin),
              _miniAction(
                Icons.folder_open_outlined,
                strings.revealFile,
                onReveal,
              ),
              _miniAction(Icons.close, strings.remove, onRemove),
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

enum _NavGlyph { workspace, settings, shield }

class _SidebarNavButton extends StatefulWidget {
  const _SidebarNavButton({
    required this.glyph,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final _NavGlyph glyph;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarNavButton> createState() => _SidebarNavButtonState();
}

class _SidebarNavButtonState extends State<_SidebarNavButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.selected ? accent : const Color(0xFF5D6760);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: widget.selected
                ? const Color(0xFFDFEAE2)
                : (_hovered
                      ? const Color(0xFFE5EBE3)
                      : const Color(0x00E5EBE3)),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CustomPaint(
                  painter: _NavIconPainter(
                    glyph: widget.glyph,
                    color: fg,
                    selected: widget.selected,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: widget.selected ? accent : ink,
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavIconPainter extends CustomPainter {
  const _NavIconPainter({
    required this.glyph,
    required this.color,
    required this.selected,
  });

  final _NavGlyph glyph;
  final Color color;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 18.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;

    switch (glyph) {
      case _NavGlyph.workspace:
        final tiles = [
          RRect.fromLTRBR(
            2.2 * s,
            2.2 * s,
            7.8 * s,
            7.8 * s,
            Radius.circular(1.7 * s),
          ),
          RRect.fromLTRBR(
            10.2 * s,
            2.2 * s,
            15.8 * s,
            7.8 * s,
            Radius.circular(1.7 * s),
          ),
          RRect.fromLTRBR(
            2.2 * s,
            10.2 * s,
            7.8 * s,
            15.8 * s,
            Radius.circular(1.7 * s),
          ),
          RRect.fromLTRBR(
            10.2 * s,
            10.2 * s,
            15.8 * s,
            15.8 * s,
            Radius.circular(1.7 * s),
          ),
        ];
        for (final r in tiles) {
          if (selected) canvas.drawRRect(r, fill);
          canvas.drawRRect(r, stroke);
        }
      case _NavGlyph.settings:
        const y1 = 5.75;
        const y2 = 12.25;
        const r = 2.4;
        // Top track + right knob
        canvas.drawLine(
          Offset(2.2 * s, y1 * s),
          Offset((11.3 - r) * s, y1 * s),
          stroke,
        );
        canvas.drawLine(
          Offset((11.3 + r) * s, y1 * s),
          Offset(15.8 * s, y1 * s),
          stroke,
        );
        // Bottom track + left knob
        canvas.drawLine(
          Offset(2.2 * s, y2 * s),
          Offset((6.7 - r) * s, y2 * s),
          stroke,
        );
        canvas.drawLine(
          Offset((6.7 + r) * s, y2 * s),
          Offset(15.8 * s, y2 * s),
          stroke,
        );
        final c1 = Offset(11.3 * s, y1 * s);
        final c2 = Offset(6.7 * s, y2 * s);
        if (selected) {
          canvas.drawCircle(c1, r * s, fill);
          canvas.drawCircle(c2, r * s, fill);
        }
        canvas.drawCircle(c1, r * s, stroke);
        canvas.drawCircle(c2, r * s, stroke);
      case _NavGlyph.shield:
        final path = Path()
          ..moveTo(9.0 * s, 2.1 * s)
          ..lineTo(14.7 * s, 4.2 * s)
          ..lineTo(14.7 * s, 8.7 * s)
          ..cubicTo(14.7 * s, 12.2 * s, 12.2 * s, 14.7 * s, 9.0 * s, 15.9 * s)
          ..cubicTo(5.8 * s, 14.7 * s, 3.3 * s, 12.2 * s, 3.3 * s, 8.7 * s)
          ..lineTo(3.3 * s, 4.2 * s)
          ..close();
        canvas.drawPath(path, stroke);
        final check = Path()
          ..moveTo(6.6 * s, 8.9 * s)
          ..lineTo(8.3 * s, 10.6 * s)
          ..lineTo(11.5 * s, 7.3 * s);
        canvas.drawPath(check, stroke);
    }
  }

  @override
  bool shouldRepaint(_NavIconPainter old) =>
      old.glyph != glyph || old.color != color || old.selected != selected;
}
