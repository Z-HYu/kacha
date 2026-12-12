import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';
import 'ai_client.dart';
import 'tool_theme.dart';

class AiDialog extends StatefulWidget {
  const AiDialog({super.key, required this.api, required this.path});
  final CaptureHostApi api;
  final String path;
  @override
  State<AiDialog> createState() => _AiDialogState();
}

class _AiDialogState extends State<AiDialog> {
  final client = AiClient();
  final prompt = TextEditingController(text: '请总结这段内容。');
  final source = TextEditingController();
  Map<String, dynamic>? prefs;
  String answer = '', error = '';
  bool sending = false, image = false, loading = true;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p =
          jsonDecode(await widget.api.getPreferences()) as Map<String, dynamic>;
      final text = await widget.api.recognizeTextFromFile(widget.path);
      if (mounted) {
        setState(() {
          prefs = p;
          source.text = text;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void cancel() {
    generation++;
    client.cancel();
    if (mounted) setState(() => sending = false);
  }

  Future<void> send() async {
    final id = ++generation;
    setState(() {
      sending = true;
      answer = '';
      error = '';
    });
    try {
      final key = await widget.api.getAiKey();
      if (!mounted || id != generation) return;
      await for (final text in client.ask(
        endpoint: Uri.parse(prefs!['aiEndpoint'] as String),
        key: key,
        model: prefs!['aiModel'] as String? ?? '',
        prompt: prompt.text,
        text: source.text,
        imagePath: image ? widget.path : null,
      )) {
        if (!mounted || id != generation) break;
        setState(() => answer += text);
      }
      if (mounted && id == generation && answer.isEmpty) {
        setState(() => error = '服务没有返回文字，请检查模型与接口是否支持流式响应。');
      }
    } catch (e) {
      if (mounted && id == generation) setState(() => error = e.toString());
    } finally {
      if (mounted && id == generation) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    generation++;
    client.cancel();
    prompt.dispose();
    source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('询问 AI'),
    content: SizedBox(
      width: 620,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading) const LinearProgressIndicator(),
            TextField(
              controller: prompt,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '你想了解什么？'),
            ),
            TextField(
              controller: source,
              maxLines: 5,
              decoration: const InputDecoration(labelText: '将发送的截图文字（可编辑）'),
            ),
            SwitchListTile(
              title: const Text('同时发送截图图片'),
              value: image,
              onChanged: sending ? null : (v) => setState(() => image = v),
            ),
            Text(
              '点击发送将把上方内容发送至 ${Uri.tryParse(prefs?['aiEndpoint'] ?? '')?.host ?? '所配置的服务'}。',
            ),
            if (answer.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: SelectableText(answer),
              ),
            if (error.isNotEmpty)
              Text(error, style: const TextStyle(color: ToolStyle.error)),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
      if (answer.isNotEmpty)
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: answer)),
          child: const Text('复制回答'),
        ),
      FilledButton(
        onPressed: sending ? cancel : (loading || prefs == null ? null : send),
        child: Text(sending ? '停止' : '发送'),
      ),
    ],
  );
}
