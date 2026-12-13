import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';
import 'ai_client.dart';
import 'l10n.dart';

const _accent = Color(0xFF277B62);
const _accentSoft = Color(0xFFE8F4EE);
const _inkPrimary = Color(0xFF1E2523);
const _inkSecondary = Color(0xFF6B756D);
const _inkMuted = Color(0xFF8C968E);
const _cardBorder = Color(0xFFE5E9E1);
const _hairlineColor = Color(0xFFEEF1EB);
const _fieldFill = Color(0xFFF7F9F5);
const _fieldBorder = Color(0xFFDFE4DC);
const _trackBg = Color(0xFFEEF1EB);
const _dangerInk = Color(0xFFB84A32);
const _dangerBg = Color(0xFFFDF1EE);
const _dangerBorder = Color(0xFFF3D4CC);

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

/// Splits a stored shortcut spec into ordered platform keycap labels.
List<String> shortcutKeyTokens(String spec, {bool? isMacOS}) {
  final mac = isMacOS ?? Platform.isMacOS;
  final normalized = switch (spec) {
    'cmdShiftA' => mac ? 'cmd+shift+A' : 'ctrl+shift+A',
    'ctrlAltA' => 'ctrl+alt+A',
    'cmdShiftX' => mac ? 'cmd+shift+X' : 'ctrl+shift+X',
    _ => spec,
  };
  final parts = normalized.split('+').where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return [spec];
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
  }
  return symbols;
}

/// Formats a stored shortcut spec into a human-friendly platform display label.
String formatShortcutSpec(String spec, {bool? isMacOS}) {
  final mac = isMacOS ?? Platform.isMacOS;
  final tokens = shortcutKeyTokens(spec, isMacOS: mac);
  return tokens.join(mac ? ' ' : ' + ');
}

bool _shortcutMatchesActual(String spec, String actual) {
  final trimmed = actual.trim();
  if (trimmed.isEmpty) return false;
  final expected = shortcutKeyTokens(spec).map((e) => e.toUpperCase()).toSet();
  final observed = trimmed
      .replaceAll('+', ' ')
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .map((e) => e.toUpperCase())
      .toSet();
  return expected.length == observed.length && expected.containsAll(observed);
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.api,
    this.onChanged,
    this.onLanguageChanged,
  });
  final CaptureHostApi api;
  final VoidCallback? onChanged;
  final ValueChanged<String>? onLanguageChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppStrings.of(context).settingsTitle)),
    body: SettingsView(
      api: api,
      onChanged: onChanged,
      onLanguageChanged: onLanguageChanged,
    ),
  );
}

class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.api,
    this.onChanged,
    this.onLanguageChanged,
  });
  final CaptureHostApi api;
  final VoidCallback? onChanged;
  final ValueChanged<String>? onLanguageChanged;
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
  bool _showApiKey = false;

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

  Map<String, dynamic> _buildPreferencesPayload(Map<String, dynamic> patch) {
    final next = {...values!, ...patch};
    // On macOS, native updatePreferences handles partial updates; avoid
    // re-triggering SMAppService or shortcut registration on unrelated edits.
    if (Platform.isMacOS) {
      if (!patch.containsKey('launchAtLogin')) next.remove('launchAtLogin');
      if (!patch.containsKey('shortcut')) next.remove('shortcut');
    }
    return next;
  }

  /// General settings apply immediately and are never blocked by AI validation.
  Future<void> _updateGeneral(Map<String, dynamic> patch) => run(() async {
    final next = _buildPreferencesPayload(patch);
    final result =
        jsonDecode(await widget.api.updatePreferences(jsonEncode(next)))
            as Map<String, dynamic>;
    if (!mounted) return;
    setState(() => values = {...?values, ...result});
    if (patch['language'] is String) {
      widget.onLanguageChanged?.call(patch['language'] as String);
    }
    widget.onChanged?.call();
  });

  Future<void> _pickAutoSaveFolder() => run(() async {
    final path = await widget.api.pickAutoSaveFolder();
    if (path != null && mounted) {
      final next = _buildPreferencesPayload({
        'autoSavePath': path,
        'autoSave': true,
      });
      final result =
          jsonDecode(await widget.api.updatePreferences(jsonEncode(next)))
              as Map<String, dynamic>;
      if (mounted) {
        setState(() => values = {...?values, ...result});
        widget.onChanged?.call();
      }
    }
  });

  Future<void> saveAi(AppStrings s) => run(() async {
    final rawEndpoint = endpoint.text.trim();
    String normalizedEndpoint = '';
    if (rawEndpoint.isNotEmpty) {
      final uri = Uri.tryParse(rawEndpoint);
      if (!AiClient.isAllowedEndpoint(uri)) {
        throw FormatException(s.aiInvalidEndpoint);
      }
      normalizedEndpoint = uri.toString();
    }
    final updated = _buildPreferencesPayload({
      'aiEndpoint': normalizedEndpoint,
      'aiModel': model.text.trim(),
    });
    if (key.text.isNotEmpty) await widget.api.setAiKey(key.text.trim());
    final result =
        jsonDecode(await widget.api.updatePreferences(jsonEncode(updated)))
            as Map<String, dynamic>;
    if (mounted) {
      setState(() {
        values = {...?values, ...result};
        key.clear();
        _showApiKey = false;
      });
      widget.onChanged?.call();
      _flashStatus(s.aiConfigSaved);
    }
  });

  InputDecoration _inputDecoration({
    String? hintText,
    Widget? suffixIcon,
  }) => InputDecoration(
    isDense: true,
    filled: true,
    fillColor: _fieldFill,
    hintText: hintText,
    hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF9AA39B)),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    suffixIcon: suffixIcon,
    suffixIconConstraints: const BoxConstraints(minHeight: 34, minWidth: 36),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: _fieldBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: _fieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: _accent, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final data = values;
    final selectedLang = (data?['language'] as String?) ?? 'system';
    final effectiveLang = ['system', 'zh', 'en'].contains(selectedLang)
        ? selectedLang
        : 'system';
    final autoSavePath = (data?['autoSavePath'] as String? ?? '').trim();
    final autoSaveOn = data?['autoSave'] == true;
    final aiConfigured =
        ((data?['aiEndpoint'] as String? ?? '').trim().isNotEmpty &&
        (data?['aiModel'] as String? ?? '').trim().isNotEmpty);

    return ListView(
      padding: const EdgeInsets.fromLTRB(38, 34, 38, 44),
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.settingsTitle,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: _inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  s.settingsSubtitle,
                  style: const TextStyle(fontSize: 12.5, color: _inkSecondary),
                ),
                const SizedBox(height: 24),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: _dangerBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _dangerBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 16,
                            color: _dangerInk,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              error!,
                              style: const TextStyle(
                                color: _dangerInk,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (data == null && error == null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: const LinearProgressIndicator(
                      minHeight: 2.5,
                      color: _accent,
                      backgroundColor: _trackBg,
                    ),
                  ),
                if (data != null) ...[
                  _sectionHeader(title: s.sectionGeneral),
                  _settingsCard(
                    children: [
                      // Row 1: Language
                      _settingRow(
                        title: s.languageLabel,
                        subtitle: s.languageSubtitle,
                        trailing: _DesktopSegmentedControl<String>(
                          value: effectiveLang,
                          enabled: !busy,
                          options: [
                            _SegmentOption('system', s.languageSystem),
                            _SegmentOption('zh', s.languageZh),
                            _SegmentOption('en', s.languageEn),
                          ],
                          onChanged: (lang) =>
                              _updateGeneral({'language': lang}),
                        ),
                      ),
                      _hairline(),
                      // Row 2: Global Capture Shortcut
                      _ShortcutRecorderRow(
                        strings: s,
                        spec: data['shortcut'] as String? ?? 'cmdShiftA',
                        actualShortcut:
                            (data['actualShortcut'] as String? ?? '').trim(),
                        enabled: !busy,
                        onRecorded: (spec) =>
                            _updateGeneral({'shortcut': spec}),
                      ),
                      _hairline(),
                      // Row 3: Auto-Save + inline path bar
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.autoSaveTitle,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: _inkPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        s.autoSaveHintShort,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: _inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 20),
                                _DesktopSwitch(
                                  value: autoSaveOn,
                                  enabled: !busy,
                                  onChanged: (v) async {
                                    if (v && autoSavePath.isEmpty) {
                                      await _pickAutoSaveFolder();
                                    } else {
                                      await _updateGeneral({'autoSave': v});
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.fromLTRB(11, 6, 6, 6),
                              decoration: BoxDecoration(
                                color: _fieldFill,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: autoSaveOn && autoSavePath.isNotEmpty
                                      ? const Color(0xFFD2E2DA)
                                      : _cardBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.folder_outlined,
                                    size: 15,
                                    color: autoSavePath.isNotEmpty
                                        ? _accent
                                        : _inkMuted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      autoSavePath.isNotEmpty
                                          ? autoSavePath
                                          : s.autoSaveUnset,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: autoSavePath.isNotEmpty
                                            ? _inkPrimary
                                            : _inkMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  _CompactGhostButton(
                                    label: autoSavePath.isNotEmpty
                                        ? s.changeFolder
                                        : s.chooseFolderShort,
                                    enabled: !busy,
                                    onPressed: _pickAutoSaveFolder,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      _hairline(),
                      // Row 4: Launch at Login
                      _settingRow(
                        title: s.launchAtLoginTitle,
                        subtitle: s.launchAtLoginSubtitle(
                          data['loginApprovalRequired'] == true,
                        ),
                        subtitleColor: data['loginApprovalRequired'] == true
                            ? _dangerInk
                            : _inkSecondary,
                        trailing: _DesktopSwitch(
                          value: data['launchAtLogin'] == true,
                          enabled: !busy,
                          onChanged: (v) =>
                              _updateGeneral({'launchAtLogin': v}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  _sectionHeader(
                    title: s.sectionAiTitle,
                    trailing: _StatusBadge(
                      ready: aiConfigured,
                      label: aiConfigured ? s.aiStatusReady : s.aiStatusUnset,
                    ),
                  ),
                  _settingsCard(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.sectionAiSubtitle,
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: _inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 16),
                            _fieldGroup(
                              label: s.aiEndpointLabel,
                              child: TextField(
                                controller: endpoint,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: _inkPrimary,
                                ),
                                decoration: _inputDecoration(
                                  hintText: s.aiEndpointHint,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final modelField = _fieldGroup(
                                  label: s.aiModelLabel,
                                  child: TextField(
                                    controller: model,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: _inkPrimary,
                                    ),
                                    decoration: _inputDecoration(
                                      hintText: s.aiModelHint,
                                    ),
                                  ),
                                );
                                final keyField = _fieldGroup(
                                  label: s.aiKeyLabelShort,
                                  trailing: data['aiKeyConfigured'] == true
                                      ? const Icon(
                                          Icons.verified_user_outlined,
                                          size: 13,
                                          color: _accent,
                                        )
                                      : null,
                                  child: TextField(
                                    controller: key,
                                    obscureText: !_showApiKey,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: _inkPrimary,
                                    ),
                                    decoration: _inputDecoration(
                                      hintText: s.aiKeyPlaceholder(
                                        data['aiKeyConfigured'] == true,
                                      ),
                                      suffixIcon: IconButton(
                                        tooltip: s.aiToggleKeyVisibility,
                                        icon: Icon(
                                          _showApiKey
                                              ? Icons.visibility_off_outlined
                                              : Icons.visibility_outlined,
                                          size: 16,
                                          color: _inkSecondary,
                                        ),
                                        onPressed: () => setState(
                                          () => _showApiKey = !_showApiKey,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                                if (constraints.maxWidth >= 520) {
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: modelField),
                                      const SizedBox(width: 14),
                                      Expanded(child: keyField),
                                    ],
                                  );
                                }
                                return Column(
                                  children: [
                                    modelField,
                                    const SizedBox(height: 14),
                                    keyField,
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      _hairline(),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            FilledButton(
                              onPressed: busy ? null : () => saveAi(s),
                              style: FilledButton.styleFrom(
                                backgroundColor: _accent,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                textStyle: const TextStyle(
                                  fontFamily: 'NotoSansSC',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(busy ? s.saving : s.saveAiConfig),
                            ),
                            if (data['aiKeyConfigured'] == true) ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => run(() async {
                                        await widget.api.setAiKey('');
                                        if (mounted) {
                                          setState(
                                            () => values!['aiKeyConfigured'] =
                                                false,
                                          );
                                          _flashStatus(s.aiKeyRemoved);
                                        }
                                      }),
                                style: TextButton.styleFrom(
                                  foregroundColor: _dangerInk,
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  textStyle: const TextStyle(
                                    fontFamily: 'NotoSansSC',
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                child: Text(s.removeApiKey),
                              ),
                            ],
                            const Spacer(),
                            if (aiStatus != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    size: 14,
                                    color: _accent,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    aiStatus!,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: _accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader({required String title, Widget? trailing}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _inkSecondary,
            letterSpacing: 0.2,
          ),
        ),
        if (trailing != null) ...[const Spacer(), trailing],
      ],
    ),
  );

  Widget _settingsCard({required List<Widget> children}) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _cardBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A1C2621),
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: Material(
        color: Colors.white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );

  Widget _hairline() => const Divider(
    height: 1,
    thickness: 1,
    color: _hairlineColor,
    indent: 18,
    endIndent: 18,
  );

  Widget _settingRow({
    required String title,
    required String subtitle,
    Color subtitleColor = _inkSecondary,
    required Widget trailing,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: _inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: subtitleColor),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),
        trailing,
      ],
    ),
  );

  Widget _fieldGroup({
    required String label,
    Widget? trailing,
    required Widget child,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF3A443E),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 5), trailing],
        ],
      ),
      const SizedBox(height: 6),
      child,
    ],
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.ready, required this.label});
  final bool ready;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: ready ? _accentSoft : _trackBg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ready ? _accent : _inkMuted,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: ready ? _accent : _inkSecondary,
          ),
        ),
      ],
    ),
  );
}

class _SegmentOption<T> {
  const _SegmentOption(this.value, this.label);
  final T value;
  final String label;
}

class _DesktopSegmentedControl<T> extends StatelessWidget {
  const _DesktopSegmentedControl({
    required this.value,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  final T value;
  final List<_SegmentOption<T>> options;
  final bool enabled;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: enabled ? 1 : 0.55,
    child: Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _trackBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E6DF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in options)
            _SegmentChip(
              label: opt.label,
              selected: opt.value == value,
              enabled: enabled,
              onTap: () {
                if (opt.value != value) onChanged(opt.value);
              },
            ),
        ],
      ),
    ),
  );
}

class _SegmentChip extends StatefulWidget {
  const _SegmentChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_SegmentChip> createState() => _SegmentChipState();
}

class _SegmentChipState extends State<_SegmentChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.enabled
        ? SystemMouseCursors.click
        : SystemMouseCursors.basic,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: GestureDetector(
      onTap: widget.enabled ? widget.onTap : null,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: widget.selected
              ? Colors.white
              : (_hovered ? const Color(0x88FFFFFF) : const Color(0x00FFFFFF)),
          borderRadius: BorderRadius.circular(6),
          boxShadow: widget.selected
              ? const [
                  BoxShadow(
                    color: Color(0x1418221E),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          widget.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
            color: widget.selected ? _inkPrimary : _inkSecondary,
          ),
        ),
      ),
    ),
  );
}

class _DesktopSwitch extends StatelessWidget {
  const _DesktopSwitch({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    enabled: enabled,
    child: MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: enabled ? () => onChanged(!value) : null,
        behavior: HitTestBehavior.opaque,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            width: 38,
            height: 22,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: value ? _accent : const Color(0xFFD5DCD2),
              borderRadius: BorderRadius.circular(11),
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x26000000),
                      blurRadius: 3,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CompactGhostButton extends StatefulWidget {
  const _CompactGhostButton({
    required this.label,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_CompactGhostButton> createState() => _CompactGhostButtonState();
}

class _CompactGhostButtonState extends State<_CompactGhostButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.enabled
        ? SystemMouseCursors.click
        : SystemMouseCursors.basic,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: GestureDetector(
      onTap: widget.enabled ? widget.onPressed : null,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: widget.enabled ? 1 : 0.5,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _hovered ? const Color(0xFFF0F4EE) : Colors.white,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _hovered ? const Color(0xFFC8D3C6) : _fieldBorder,
            ),
          ),
          child: Text(
            widget.label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _inkPrimary,
            ),
          ),
        ),
      ),
    ),
  );
}

class _ShortcutRecorderRow extends StatefulWidget {
  const _ShortcutRecorderRow({
    required this.strings,
    required this.spec,
    required this.actualShortcut,
    required this.enabled,
    required this.onRecorded,
  });
  final AppStrings strings;
  final String spec;
  final String actualShortcut;
  final bool enabled;
  final ValueChanged<String> onRecorded;

  @override
  State<_ShortcutRecorderRow> createState() => _ShortcutRecorderRowState();
}

class _ShortcutRecorderRowState extends State<_ShortcutRecorderRow> {
  final _focusNode = FocusNode();
  bool _recording = false;
  bool _hovered = false;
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
        _warning = widget.strings.shortcutInvalidWarning(Platform.isMacOS);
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
    final s = widget.strings;
    final tokens = shortcutKeyTokens(widget.spec);
    final hasConflict = widget.actualShortcut.isEmpty;
    final mismatch =
        !hasConflict &&
        !_shortcutMatchesActual(widget.spec, widget.actualShortcut);

    final String subtitleText;
    final Color subtitleColor;
    if (_warning != null) {
      subtitleText = _warning!;
      subtitleColor = _dangerInk;
    } else if (_recording) {
      subtitleText = s.shortcutPressHint;
      subtitleColor = _accent;
    } else if (hasConflict) {
      subtitleText = s.shortcutActiveHint('');
      subtitleColor = _dangerInk;
    } else if (mismatch) {
      subtitleText = s.shortcutActiveHint(widget.actualShortcut);
      subtitleColor = _inkSecondary;
    } else {
      subtitleText = s.shortcutSubtitle;
      subtitleColor = _inkSecondary;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: (_, e) => _handleKey(e),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.shortcutLabel,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitleText,
                    style: TextStyle(fontSize: 12, color: subtitleColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            MouseRegion(
              cursor: widget.enabled
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                onTap: widget.enabled
                    ? (_recording ? _stopRecording : _beginRecording)
                    : null,
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 130),
                  height: 34,
                  padding: EdgeInsets.fromLTRB(_recording ? 11 : 6, 0, 10, 0),
                  decoration: BoxDecoration(
                    color: _recording
                        ? _accentSoft
                        : (_hovered ? const Color(0xFFF1F5EF) : _fieldFill),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _recording
                          ? _accent
                          : (_hovered ? const Color(0xFFC5D2C4) : _fieldBorder),
                      width: _recording ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (_recording) ...[
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: _accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _liveModifiers.isNotEmpty
                              ? _liveModifiers
                              : s.shortcutRecording,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _accent,
                          ),
                        ),
                      ] else ...[
                        for (var i = 0; i < tokens.length; i++) ...[
                          if (i > 0) const SizedBox(width: 4),
                          _KeycapChip(label: tokens[i]),
                        ],
                        Container(
                          width: 1,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: 9),
                          color: const Color(0xFFE0E5DD),
                        ),
                        Text(
                          s.shortcutClickToRecord,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: _inkMuted,
                            height: 1.0,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _ResetShortcutButton(
              tooltip: s.shortcutResetDefault,
              enabled: widget.enabled,
              onPressed: () {
                _stopRecording();
                widget.onRecorded(
                  Platform.isMacOS ? 'cmd+shift+A' : 'ctrl+shift+A',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ResetShortcutButton extends StatefulWidget {
  const _ResetShortcutButton({
    required this.tooltip,
    required this.enabled,
    required this.onPressed,
  });

  final String tooltip;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_ResetShortcutButton> createState() => _ResetShortcutButtonState();
}

class _ResetShortcutButtonState extends State<_ResetShortcutButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.tooltip,
    child: MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onPressed : null,
        behavior: HitTestBehavior.opaque,
        child: Opacity(
          opacity: widget.enabled ? 1 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered ? const Color(0xFFF0F4EE) : _fieldFill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _hovered ? const Color(0xFFC5D2C4) : _fieldBorder,
              ),
            ),
            child: Icon(
              Icons.restart_alt_rounded,
              size: 16,
              color: _hovered ? _inkPrimary : _inkSecondary,
            ),
          ),
        ),
      ),
    ),
  );
}

class _KeycapChip extends StatelessWidget {
  const _KeycapChip({required this.label});
  final String label;

  static const _macSymbols = {'⌃', '⌥', '⇧', '⌘'};

  @override
  Widget build(BuildContext context) {
    final isSymbol = _macSymbols.contains(label);
    return Container(
      height: 22,
      constraints: const BoxConstraints(minWidth: 22),
      padding: EdgeInsets.symmetric(horizontal: isSymbol ? 5 : 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: const Color(0xFFD9E0D6)),
        boxShadow: const [
          BoxShadow(color: Color(0x1418221E), offset: Offset(0, 1)),
        ],
      ),
      child: Text(
        label,
        strutStyle: const StrutStyle(forceStrutHeight: true, height: 1.0),
        textHeightBehavior: const TextHeightBehavior(
          applyHeightToFirstAscent: false,
          applyHeightToLastDescent: false,
        ),
        style: TextStyle(
          fontSize: isSymbol ? 12.5 : 11.5,
          fontWeight: FontWeight.w500,
          color: _inkPrimary,
          height: 1.0,
        ),
      ),
    );
  }
}
