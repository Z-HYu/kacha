import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';
import 'ai_client.dart';

const _shortcutAccent = Color(0xFF277B62);

/// Maps a Flutter LogicalKeyboardKey to our canonical cross-platform key token.
String? shortcutKeyToken(LogicalKeyboardKey key) {
  final id = key.keyId;
  if (id >= LogicalKeyboardKey.keyA.keyId &&
      id <= LogicalKeyboardKey.keyZ.keyId) {
    return String.fromCharCode(
      'A'.codeUnitAt(0) + (id - LogicalKeyboardKey.keyA.keyId),
    );
  }
  if (id >= LogicalKeyboardKey.digit0.keyId &&
      id <= LogicalKeyboardKey.digit9.keyId) {
    return String.fromCharCode(
      '0'.codeUnitAt(0) + (id - LogicalKeyboardKey.digit0.keyId),
    );
  }
  if (id >= LogicalKeyboardKey.f1.keyId && id <= LogicalKeyboardKey.f12.keyId) {
    return 'F${id - LogicalKeyboardKey.f1.keyId + 1}';
  }
  if (key == LogicalKeyboardKey.space) return 'Space';
  if (key == LogicalKeyboardKey.minus) return 'Minus';
  if (key == LogicalKeyboardKey.equal) return 'Equal';
  if (key == LogicalKeyboardKey.bracketLeft) return 'BracketLeft';
  if (key == LogicalKeyboardKey.bracketRight) return 'BracketRight';
  if (key == LogicalKeyboardKey.semicolon) return 'Semicolon';
  if (key == LogicalKeyboardKey.quoteSingle) return 'Quote';
  if (key == LogicalKeyboardKey.comma) return 'Comma';
  if (key == LogicalKeyboardKey.period) return 'Period';
  if (key == LogicalKeyboardKey.slash) return 'Slash';
  if (key == LogicalKeyboardKey.backquote) return 'Backquote';
  if (key == LogicalKeyboardKey.backslash) return 'Backslash';
  return null;
}

bool _isModifierKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.metaLeft ||
    key == LogicalKeyboardKey.metaRight ||
    key == LogicalKeyboardKey.meta ||
    key == LogicalKeyboardKey.controlLeft ||
    key == LogicalKeyboardKey.controlRight ||
    key == LogicalKeyboardKey.control ||
    key == LogicalKeyboardKey.altLeft ||
    key == LogicalKeyboardKey.altRight ||
    key == LogicalKeyboardKey.alt ||
    key == LogicalKeyboardKey.shiftLeft ||
    key == LogicalKeyboardKey.shiftRight ||
    key == LogicalKeyboardKey.shift;

/// Builds a canonical shortcut spec (e.g. "cmd+shift+4") from modifier flags and key.
/// Returns null if the key is a modifier-only press or invalid combination.
String? buildShortcutSpec({
  required LogicalKeyboardKey key,
  required bool meta,
  required bool control,
  required bool alt,
  required bool shift,
}) {
  if (_isModifierKey(key)) return null;
  final token = shortcutKeyToken(key);
  if (token == null) return null;
  final isFn =
      token.startsWith('F') &&
      token.length >= 2 &&
      int.tryParse(token.substring(1)) != null;
  if (!meta && !control && !alt && !isFn) return null;
  final parts = <String>[
    if (control) 'ctrl',
    if (alt) 'alt',
    if (shift) 'shift',
    if (meta) 'cmd',
    token,
  ];
  return parts.join('+');
}

/// Formats a stored shortcut spec into a human-friendly platform display label.
String formatShortcutSpec(String spec, {bool? isMacOS}) {
  final mac = isMacOS ?? Platform.isMacOS;
  final normalized = switch (spec) {
    'cmdShiftA' => mac ? 'cmd+shift+A' : 'ctrl+shift+A',
    'ctrlAltA' => 'ctrl+alt+A',
    'cmdShiftX' => mac ? 'cmd+shift+X' : 'ctrl+shift+X',
    _ => spec,
  };
  final parts = normalized.split('+').where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return spec;
  final rawKey = parts.last;
  final keyLabel = switch (rawKey.toUpperCase()) {
    'SPACE' => 'Space',
    'MINUS' => '-',
    'EQUAL' => '=',
    'BRACKETLEFT' => '[',
    'BRACKETRIGHT' => ']',
    'SEMICOLON' => ';',
    'QUOTE' => "'",
    'COMMA' => ',',
    'PERIOD' => '.',
    'SLASH' => '/',
    'BACKQUOTE' => '`',
    'BACKSLASH' => r'\',
    _ => rawKey.toUpperCase(),
  };
  final mods = parts
      .sublist(0, parts.length - 1)
      .map((e) => e.toLowerCase())
      .toSet();
  final symbols = <String>[];
  if (mac) {
    if (mods.contains('ctrl') || mods.contains('control')) symbols.add('⌃');
    if (mods.contains('alt') ||
        mods.contains('opt') ||
        mods.contains('option')) {
      symbols.add('⌥');
    }
    if (mods.contains('shift')) symbols.add('⇧');
    if (mods.contains('cmd') ||
        mods.contains('meta') ||
        mods.contains('command')) {
      symbols.add('⌘');
    }
    symbols.add(keyLabel);
    return symbols.join(' ');
  } else {
    if (mods.contains('ctrl') || mods.contains('control')) symbols.add('Ctrl');
    if (mods.contains('alt') ||
        mods.contains('opt') ||
        mods.contains('option')) {
      symbols.add('Alt');
    }
    if (mods.contains('shift')) symbols.add('Shift');
    if (mods.contains('cmd') || mods.contains('meta') || mods.contains('win')) {
      symbols.add('Win');
    }
    symbols.add(keyLabel);
    return symbols.join(' + ');
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.api, this.onChanged});
  final CaptureHostApi api;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('设置')),
    body: SettingsView(api: api, onChanged: onChanged),
  );
}

class SettingsView extends StatefulWidget {
  const SettingsView({super.key, required this.api, this.onChanged});
  final CaptureHostApi api;
  final VoidCallback? onChanged;
  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  Map<String, dynamic>? values;
  final endpoint = TextEditingController(),
      model = TextEditingController(),
      key = TextEditingController();
  String? error;
  String? aiStatus;
  Timer? _statusTimer;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    endpoint.dispose();
    model.dispose();
    key.dispose();
    super.dispose();
  }

  void _flashStatus(String message) {
    _statusTimer?.cancel();
    if (!mounted) return;
    setState(() => aiStatus = message);
    _statusTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => aiStatus = null);
    });
  }

  Future<void> load() async {
    try {
      final data =
          jsonDecode(await widget.api.getPreferences()) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        values = data;
        endpoint.text = data['aiEndpoint'] as String? ?? '';
        model.text = data['aiModel'] as String? ?? '';
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is PlatformException
              ? (e.message ?? e.code)
              : e.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// General settings apply immediately and are never blocked by AI validation.
  Future<void> _updateGeneral(Map<String, dynamic> patch) => run(() async {
    final next = {...values!, ...patch};
    final result =
        jsonDecode(await widget.api.updatePreferences(jsonEncode(next)))
            as Map<String, dynamic>;
    if (!mounted) return;
    setState(() => values = result);
    widget.onChanged?.call();
  });

  Future<void> saveAi() => run(() async {
    final rawEndpoint = endpoint.text.trim();
    String normalizedEndpoint = '';
    if (rawEndpoint.isNotEmpty) {
      final uri = Uri.tryParse(rawEndpoint);
      if (!AiClient.isAllowedEndpoint(uri)) {
        throw const FormatException(
          'AI 地址需为完整 HTTPS 地址，或本机 http://localhost / 127.0.0.1 地址，且不包含用户名密码。',
        );
      }
      normalizedEndpoint = uri.toString();
    }
    final updated = {
      ...values!,
      'aiEndpoint': normalizedEndpoint,
      'aiModel': model.text.trim(),
    };
    if (key.text.isNotEmpty) await widget.api.setAiKey(key.text.trim());
    final result =
        jsonDecode(await widget.api.updatePreferences(jsonEncode(updated)))
            as Map<String, dynamic>;
    if (mounted) {
      setState(() {
        values = result;
        key.clear();
      });
      widget.onChanged?.call();
      _flashStatus('AI 配置已保存');
    }
  });

  String _shortcutHint(Map<String, dynamic> data) {
    final actual = (data['actualShortcut'] as String? ?? '').trim();
    if (actual.isEmpty) {
      return '当前快捷键被其他应用占用，请点击上方录制其他组合键。';
    }
    return '当前实际生效：$actual';
  }

  @override
  Widget build(BuildContext context) {
    final data = values;
    return ListView(
      padding: const EdgeInsets.fromLTRB(38, 34, 38, 36),
      children: [
        const Text(
          '设置',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          '常规项修改后即时生效，无需手动保存。',
          style: TextStyle(fontSize: 12, color: Color(0xFF788175)),
        ),
        const SizedBox(height: 20),
        if (data == null && error == null) const LinearProgressIndicator(),
        if (data != null) ...[
          _sectionCard(
            title: '截图与系统',
            children: [
              _ShortcutRecorder(
                spec: data['shortcut'] as String? ?? 'cmdShiftA',
                actualHint: _shortcutHint(data),
                enabled: !busy,
                onRecorded: (spec) => _updateGeneral({'shortcut': spec}),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('复制或录屏完成时自动保存到文件夹'),
                subtitle: Text(
                  (data['autoSavePath'] as String? ?? '').isEmpty
                      ? '尚未选择文件夹；按 ⌘S 仍可单独另存为'
                      : '${data['autoSavePath']}（按 ⌘S 仍可单独另存为）',
                ),
                value: data['autoSave'] == true,
                onChanged: busy
                    ? null
                    : (v) async {
                        if (v &&
                            (data['autoSavePath'] as String? ?? '').isEmpty) {
                          await run(() async {
                            final path = await widget.api.pickAutoSaveFolder();
                            if (path != null && mounted) {
                              final next = {
                                ...values!,
                                'autoSavePath': path,
                                'autoSave': true,
                              };
                              final result =
                                  jsonDecode(
                                        await widget.api.updatePreferences(
                                          jsonEncode(next),
                                        ),
                                      )
                                      as Map<String, dynamic>;
                              if (mounted) {
                                setState(() => values = result);
                                widget.onChanged?.call();
                              }
                            }
                          });
                        } else {
                          await _updateGeneral({'autoSave': v});
                        }
                      },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final path = await widget.api.pickAutoSaveFolder();
                          if (path != null && mounted) {
                            final next = {
                              ...values!,
                              'autoSavePath': path,
                              'autoSave': true,
                            };
                            final result =
                                jsonDecode(
                                      await widget.api.updatePreferences(
                                        jsonEncode(next),
                                      ),
                                    )
                                    as Map<String, dynamic>;
                            if (mounted) {
                              setState(() => values = result);
                              widget.onChanged?.call();
                            }
                          }
                        }),
                  icon: const Icon(Icons.folder_open_outlined, size: 17),
                  label: const Text('选择自动保存文件夹'),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('登录后启动 Kacha'),
                subtitle: Text(
                  data['loginApprovalRequired'] == true
                      ? '请在系统设置的登录项中批准'
                      : '启动后静默驻留菜单栏',
                ),
                value: data['launchAtLogin'] == true,
                onChanged: busy
                    ? null
                    : (v) => _updateGeneral({'launchAtLogin': v}),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _sectionCard(
            title: 'AI · 自带密钥（可选）',
            subtitle:
                '只有点击「发送」才会提交内容。支持远端 HTTPS 或本机 http://localhost 服务（如 Ollama）；留空即可关闭，不影响本地功能。',
            children: [
              TextField(
                controller: endpoint,
                decoration: const InputDecoration(
                  labelText: '兼容 Chat Completions 的接口地址',
                  hintText:
                      'https://api.openai.com/v1/chat/completions 或 http://localhost:11434/v1/chat/completions',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: model,
                decoration: const InputDecoration(labelText: '模型名称（由服务提供方指定）'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: key,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: data['aiKeyConfigured'] == true
                      ? 'API Key 已保存；留空保持原值'
                      : 'API Key（保存到系统凭据库；本机服务可留空）',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  FilledButton(
                    onPressed: busy ? null : saveAi,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                    ),
                    child: Text(busy ? '正在保存…' : '保存 AI 配置'),
                  ),
                  if (data['aiKeyConfigured'] == true) ...[
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              await widget.api.setAiKey('');
                              if (mounted) {
                                setState(
                                  () => values!['aiKeyConfigured'] = false,
                                );
                                _flashStatus('已移除 API Key');
                              }
                            }),
                      child: const Text('移除 API Key'),
                    ),
                  ],
                  if (aiStatus != null) ...[
                    const SizedBox(width: 12),
                    Text(
                      aiStatus!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: _shortcutAccent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEEE9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                error!,
                style: const TextStyle(color: Color(0xFFA4482E), fontSize: 12),
              ),
            ),
          ),
      ],
    );
  }

  Widget _sectionCard({
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Color(0xFFE3E7DF)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12, color: Color(0xFF788175)),
            ),
          ],
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );
}

class _ShortcutRecorder extends StatefulWidget {
  const _ShortcutRecorder({
    required this.spec,
    required this.actualHint,
    required this.enabled,
    required this.onRecorded,
  });
  final String spec;
  final String actualHint;
  final bool enabled;
  final ValueChanged<String> onRecorded;

  @override
  State<_ShortcutRecorder> createState() => _ShortcutRecorderState();
}

class _ShortcutRecorderState extends State<_ShortcutRecorder> {
  final _focusNode = FocusNode();
  bool _recording = false;
  String? _warning;
  String _liveModifiers = '';

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus && _recording) {
        setState(() {
          _recording = false;
          _liveModifiers = '';
          _warning = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _beginRecording() {
    if (!widget.enabled) return;
    setState(() {
      _recording = true;
      _warning = null;
      _liveModifiers = '';
    });
    _focusNode.requestFocus();
  }

  void _stopRecording() {
    setState(() {
      _recording = false;
      _liveModifiers = '';
      _warning = null;
    });
    _focusNode.unfocus();
  }

  String _formatHeldModifiers() {
    final kb = HardwareKeyboard.instance;
    final parts = <String>[];
    if (Platform.isMacOS) {
      if (kb.isControlPressed) parts.add('⌃');
      if (kb.isAltPressed) parts.add('⌥');
      if (kb.isShiftPressed) parts.add('⇧');
      if (kb.isMetaPressed) parts.add('⌘');
      return parts.isEmpty ? '' : '${parts.join(' ')} …';
    }
    if (kb.isControlPressed) parts.add('Ctrl');
    if (kb.isAltPressed) parts.add('Alt');
    if (kb.isShiftPressed) parts.add('Shift');
    if (kb.isMetaPressed) parts.add('Win');
    return parts.isEmpty ? '' : '${parts.join(' + ')} + …';
  }

  KeyEventResult _handleKey(KeyEvent event) {
    if (!_recording) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      setState(() => _liveModifiers = _formatHeldModifiers());
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _stopRecording();
      return KeyEventResult.handled;
    }
    if (_isModifierKey(event.logicalKey)) {
      setState(() {
        _liveModifiers = _formatHeldModifiers();
        _warning = null;
      });
      return KeyEventResult.handled;
    }
    final kb = HardwareKeyboard.instance;
    final spec = buildShortcutSpec(
      key: event.logicalKey,
      meta: kb.isMetaPressed,
      control: kb.isControlPressed,
      alt: kb.isAltPressed,
      shift: kb.isShiftPressed,
    );
    if (spec == null) {
      setState(() {
        _warning = Platform.isMacOS
            ? '请配合 ⌘ / ⌃ / ⌥ 修饰键按下字母/数字，或直接按 F1–F12 功能键'
            : '请配合 Ctrl / Alt 修饰键按下字母/数字，或直接按 F1–F12 功能键';
      });
      return KeyEventResult.handled;
    }
    setState(() {
      _recording = false;
      _liveModifiers = '';
      _warning = null;
    });
    _focusNode.unfocus();
    widget.onRecorded(spec);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final displayLabel = formatShortcutSpec(widget.spec);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '全局截图快捷键',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Focus(
          focusNode: _focusNode,
          onKeyEvent: (_, e) => _handleKey(e),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: widget.enabled
                      ? (_recording ? _stopRecording : _beginRecording)
                      : null,
                  borderRadius: BorderRadius.circular(10),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _recording
                          ? const Color(0xFFE7F3EC)
                          : const Color(0xFFF6F8F4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _recording
                            ? _shortcutAccent
                            : const Color(0xFFDCE3D8),
                        width: _recording ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _recording
                              ? Icons.fiber_manual_record
                              : Icons.keyboard_outlined,
                          size: 16,
                          color: _recording
                              ? _shortcutAccent
                              : const Color(0xFF6B746C),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _recording
                                ? (_liveModifiers.isNotEmpty
                                      ? _liveModifiers
                                      : '请按下新的快捷键组合（Esc 取消）')
                                : displayLabel,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: _recording
                                  ? _shortcutAccent
                                  : const Color(0xFF202726),
                            ),
                          ),
                        ),
                        Text(
                          _recording ? '正在录制…' : '点击录制',
                          style: TextStyle(
                            fontSize: 11,
                            color: _recording
                                ? _shortcutAccent
                                : const Color(0xFF788175),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: widget.enabled
                    ? () {
                        _stopRecording();
                        widget.onRecorded(
                          Platform.isMacOS ? 'cmd+shift+A' : 'ctrl+shift+A',
                        );
                      }
                    : null,
                child: const Text('恢复默认'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _warning ?? widget.actualHint,
          style: TextStyle(
            fontSize: 11,
            color: _warning != null
                ? const Color(0xFFA4482E)
                : const Color(0xFF788175),
          ),
        ),
      ],
    );
  }
}
