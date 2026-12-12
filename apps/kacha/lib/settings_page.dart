import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.api});
  final CaptureHostApi api;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Map<String, dynamic>? values;
  final endpoint = TextEditingController(),
      model = TextEditingController(),
      key = TextEditingController();
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data =
          jsonDecode(await widget.api.getPreferences()) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        values = data;
        endpoint.text = data['aiEndpoint'] ?? '';
        model.text = data['aiModel'] ?? '';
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
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() => run(() async {
    final uri = Uri.tryParse(endpoint.text.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw const FormatException('AI 地址需为完整 HTTPS 接口地址，不包含用户名或密码。');
    }
    final updated = {
      ...values!,
      'aiEndpoint': uri.toString(),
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('设置已保存')));
    }
  });
  @override
  void dispose() {
    endpoint.dispose();
    model.dispose();
    key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('设置')),
    body: ListView(
      padding: const EdgeInsets.all(28),
      children: [
        if (values == null && error == null) const LinearProgressIndicator(),
        if (values != null) ...[
          const Text(
            '截图',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          DropdownButtonFormField<String>(
            initialValue: values!['shortcut'] as String? ?? 'cmdShiftA',
            decoration: const InputDecoration(labelText: '全局截图快捷键'),
            items: const [
              DropdownMenuItem(
                value: 'cmdShiftA',
                child: Text('⌘⇧A / Ctrl+Shift+A'),
              ),
              DropdownMenuItem(
                value: 'ctrlAltA',
                child: Text('⌃⌥A / Ctrl+Alt+A'),
              ),
              DropdownMenuItem(
                value: 'cmdShiftX',
                child: Text('⌘⇧X / Ctrl+Shift+X'),
              ),
            ],
            onChanged: busy
                ? null
                : (v) => setState(() => values!['shortcut'] = v),
          ),
          SwitchListTile(
            title: const Text('截图后自动保存'),
            subtitle: Text(values!['autoSavePath'] as String? ?? ''),
            value: values!['autoSave'] == true,
            onChanged: busy
                ? null
                : (v) => setState(() => values!['autoSave'] = v),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      final path = await widget.api.pickAutoSaveFolder();
                      if (path != null && mounted) {
                        setState(() {
                          values!['autoSavePath'] = path;
                          values!['autoSave'] = true;
                        });
                      }
                    }),
              child: const Text('选择自动保存文件夹'),
            ),
          ),
          SwitchListTile(
            title: const Text('登录后启动 Kacha'),
            subtitle: Text(
              values!['loginApprovalRequired'] == true
                  ? '请在系统设置的登录项中批准'
                  : '启动后驻留菜单栏',
            ),
            value: values!['launchAtLogin'] == true,
            onChanged: busy
                ? null
                : (v) => setState(() => values!['launchAtLogin'] = v),
          ),
          const Divider(height: 40),
          const Text(
            'AI · 自带密钥',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const Text('只有点击“发送”才会将选中的文字或图片发送到下方服务。没有密钥也能使用全部本地功能。'),
          TextField(
            controller: endpoint,
            decoration: const InputDecoration(
              labelText: '兼容 Chat Completions 的 HTTPS 完整地址',
            ),
          ),
          TextField(
            controller: model,
            decoration: const InputDecoration(labelText: '模型名称（由服务提供方指定）'),
          ),
          TextField(
            controller: key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: values!['aiKeyConfigured'] == true
                  ? 'API Key 已保存；留空保持原值'
                  : 'API Key（保存到系统凭据库）',
            ),
          ),
          if (values!['aiKeyConfigured'] == true)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        await widget.api.setAiKey('');
                        if (mounted) {
                          setState(() => values!['aiKeyConfigured'] = false);
                        }
                      }),
                child: const Text('移除 API Key'),
              ),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(busy ? '正在保存…' : '保存设置'),
          ),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(error!, style: const TextStyle(color: Colors.red)),
          ),
      ],
    ),
  );
}
