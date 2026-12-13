import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';
import 'ai_client.dart';
import 'l10n.dart';
import 'tool_theme.dart';

class AiDialog extends StatefulWidget {
  const AiDialog({
    super.key,
    required this.api,
    required this.path,
    this.onOpenSettings,
  });
  final CaptureHostApi api;
  final String path;
  final VoidCallback? onOpenSettings;
  @override
  State<AiDialog> createState() => _AiDialogState();
}

class _AiDialogState extends State<AiDialog> {
  final client = AiClient();
  final prompt = TextEditingController();
  final source = TextEditingController();
  Map<String, dynamic>? prefs;
  String answer = '', error = '';
  bool sending = false, image = false, loading = true, copied = false;
  bool _promptInitialized = false;
  Timer? _copiedTimer;
  int generation = 0;

  bool get _isConfigured {
    final p = prefs;
    if (p == null) return false;
    final endpoint = Uri.tryParse((p['aiEndpoint'] as String? ?? '').trim());
    final model = (p['aiModel'] as String? ?? '').trim();
    if (!AiClient.isAllowedEndpoint(endpoint) || model.isEmpty) return false;
    if (endpoint!.scheme == 'https' && p['aiKeyConfigured'] != true) {
      return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_promptInitialized) {
      _promptInitialized = true;
      prompt.text = AppStrings.of(context).aiDefaultPrompt;
    }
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
          // Auto-enable sending the image when OCR finds no text (charts, UI, photos).
          if (text.trim().isEmpty) image = true;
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

  Future<void> send(AppStrings s) async {
    final id = ++generation;
    setState(() {
      sending = true;
      answer = '';
      error = '';
    });
    try {
      final key = await widget.api.getAiKey();
      if (!mounted || id != generation) return;
      final endpoint = Uri.parse((prefs!['aiEndpoint'] as String).trim());
      await for (final text in client.ask(
        endpoint: endpoint,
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
        setState(() => error = s.aiEmptyResponse);
      }
    } catch (e) {
      if (mounted && id == generation) setState(() => error = e.toString());
    } finally {
      if (mounted && id == generation) setState(() => sending = false);
    }
  }

  Future<void> _copyAnswer() async {
    await Clipboard.setData(ClipboardData(text: answer));
    _copiedTimer?.cancel();
    if (!mounted) return;
    setState(() => copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => copied = false);
    });
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    generation++;
    client.cancel();
    prompt.dispose();
    source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final host =
        Uri.tryParse(prefs?['aiEndpoint'] as String? ?? '')?.host ??
        s.aiConfiguredHostFallback;
    return AlertDialog(
      title: Text(s.aiDialogTitle),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (!loading && prefs != null && !_isConfigured)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: ToolStyle.field,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ToolStyle.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.aiNotConfigured,
                          style: const TextStyle(
                            color: ToolStyle.error,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (widget.onOpenSettings != null)
                        TextButton(
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onOpenSettings!();
                          },
                          child: Text(s.goToSettings),
                        ),
                    ],
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 96,
                    height: 76,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: ToolStyle.field,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ToolStyle.border),
                    ),
                    child: Image.file(
                      File(widget.path),
                      fit: BoxFit.contain,
                      cacheWidth: 192,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.image_outlined,
                        color: ToolStyle.secondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: prompt,
                      maxLines: 2,
                      decoration: InputDecoration(labelText: s.aiPromptLabel),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: source,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: s.aiSourceLabel,
                  hintText: s.aiSourceHint,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.aiIncludeImage),
                value: image,
                onChanged: sending ? null : (v) => setState(() => image = v),
              ),
              Text(
                s.aiSendNotice(host),
                style: const TextStyle(
                  fontSize: 11,
                  color: ToolStyle.secondary,
                ),
              ),
              if (answer.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ToolStyle.field,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: ToolStyle.border),
                  ),
                  child: SelectableText(answer),
                ),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    error,
                    style: const TextStyle(color: ToolStyle.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.close),
        ),
        if (answer.isNotEmpty)
          TextButton(
            onPressed: _copyAnswer,
            child: Text(copied ? s.copiedCheck : s.copyAnswer),
          ),
        FilledButton(
          onPressed: sending
              ? cancel
              : (loading || !_isConfigured ? null : () => send(s)),
          child: Text(sending ? s.stop : s.send),
        ),
      ],
    );
  }
}
