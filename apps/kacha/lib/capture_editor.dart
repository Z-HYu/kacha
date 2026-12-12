import 'dart:math' as math;
import 'capture_regions.dart';
import 'package:annotation_engine/annotation_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

class CaptureEditor extends StatefulWidget {
  const CaptureEditor({
    super.key,
    required this.api,
    required this.session,
    required this.display,
    required this.initialAction,
    required this.caps,
    required this.onCancel,
    required this.onComplete,
  });
  final CaptureHostApi api;
  final CaptureSession session;
  final DisplaySnapshot display;
  final CaptureCapabilities caps;
  final String initialAction;
  final Future<void> Function() onCancel;
  final Future<void> Function(String, String, double) onComplete;
  @override
  State<CaptureEditor> createState() => _CaptureEditorState();
}

class _CaptureEditorState extends State<CaptureEditor> {
  final history = AnnotationHistory();
  final focus = FocusNode();
  Rect? selection;
  List<CaptureRegion> regions = [];
  List<CaptureRegion> candidates = [];
  int candidateIndex = 0;
  bool detecting = true;
  bool hasCursor = false;
  CaptureRegion? get candidate =>
      candidates.isEmpty ? null : candidates[candidateIndex];
  Offset? origin;
  Offset cursor = Offset.zero;
  AnnotationTool tool = AnnotationTool.rectangle;
  List<Offset> draft = [];
  Color color = const Color(0xFFFF665C);
  bool exporting = false, sampling = false, editingText = false;
  late String selectedAction;
  bool get liveSelection =>
      ['scroll', 'mp4', 'mov', 'gif'].contains(selectedAction);
  Rect? transformStart;
  Offset? transformOrigin;
  int? resizeCorner;
  int? redactedTexture;
  int previewRevision = 0;
  List<CaptureRegion> get redactions => history.items
      .where(
        (a) => a.tool == AnnotationTool.mosaic || a.tool == AnnotationTool.blur,
      )
      .map((a) {
        final r = Rect.fromPoints(a.points.first, a.points.last);
        return CaptureRegion(
          x: r.left,
          y: r.top,
          width: r.width,
          height: r.height,
          kind: a.tool == AnnotationTool.blur ? 'blur' : 'mosaic',
        );
      })
      .toList();
  Future<void> updatePrivacyPreview() async {
    final revision = ++previewRevision;
    if (redactions.isEmpty) {
      if (mounted) setState(() => redactedTexture = null);
      return;
    }
    try {
      final texture = await widget.api.renderRedactedPreview(
        widget.session.sessionId,
        widget.display.displayId,
        redactions,
      );
      if (mounted && revision == previewRevision) {
        setState(() => redactedTexture = texture);
      }
    } catch (_) {
      if (mounted) setState(() => error = '隐私滤镜预览失败，请撤销后重试。');
    }
  }

  Future<void> tap(Offset point) async {
    if (selection == null) {
      confirmCandidate(point);
      return;
    }
    if (tool != AnnotationTool.text ||
        exporting ||
        !selection!.contains(point)) {
      return;
    }
    editingText = true;
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _TextAnnotationDialog(),
    );
    editingText = false;
    if (!mounted) return;
    if (value != null && value.trim().isNotEmpty) {
      history.add(
        Annotation(
          tool: AnnotationTool.text,
          points: [point],
          text: value,
          color: color,
        ),
      );
    }
    focus.requestFocus();
  }

  void chooseLiveMode(String mode) {
    if (selection == null) {
      setState(() => selectedAction = mode);
    } else {
      startLive(mode);
    }
  }

  Future<void> startLive(String mode) async {
    if (selection == null || exporting) return;
    var audio = false, mic = false, fps = 30;
    if (mode == 'mp4' || mode == 'mov') {
      editingText = true;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text('${mode.toUpperCase()} 录制选项'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('录制系统声音'),
                  value: audio,
                  onChanged: (v) => update(() => audio = v),
                ),
                SwitchListTile(
                  title: const Text('录制麦克风'),
                  value: mic,
                  onChanged: (v) => update(() => mic = v),
                ),
                SwitchListTile(
                  title: const Text('60 帧/秒'),
                  value: fps == 60,
                  onChanged: (v) => update(() => fps = v ? 60 : 30),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('开始录制'),
              ),
            ],
          ),
        ),
      );
      editingText = false;
      if (ok != true || !mounted) return;
    }
    setState(() => exporting = true);
    final r = selection!;
    try {
      await widget.api.startLiveCapture(
        LiveCaptureConfig(
          sessionId: widget.session.sessionId,
          displayId: widget.display.displayId,
          rect: [r.left, r.top, r.width, r.height],
          mode: mode,
          systemAudio: audio,
          microphone: mic,
          fps: fps,
        ),
      );
    } catch (e) {
      if (mounted) {
        if (e is PlatformException && e.code == 'auto-scroll-permission') {
          setState(() {
            exporting = false;
            editingText = true;
          });
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('允许自动滚动'),
              content: const Text(
                'Kacha 需要辅助功能权限，才能在你选中的窗口内自动滚动。授权后重新开始自动长截图；普通截图无需此权限。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    final api = widget.api;
                    await widget.onCancel();
                    try {
                      await api.requestAutoScrollAccess();
                    } on PlatformException catch (error) {
                      debugPrint(
                        'Unable to open auto-scroll access: ${error.code}',
                      );
                    }
                  },
                  child: const Text('前往授权'),
                ),
              ],
            ),
          );
          editingText = false;
        }
        if (!mounted) return;
        setState(() {
          error = e is PlatformException ? e.message : e.toString();
          exporting = false;
        });
      }
    }
  }

  String? error;
  PixelPatch? patch;
  DateTime lastSample = DateTime(2000);
  Size get bounds =>
      Size(widget.display.logicalWidth, widget.display.logicalHeight);
  @override
  void initState() {
    super.initState();
    selectedAction = widget.initialAction;
    history.addListener(_refresh);
    focus.requestFocus();
    regions = widget.display.regions ?? [];
    loadRegions();
  }

  Future<void> loadRegions() async {
    try {
      final detected = await widget.api.detectCaptureRegions(
        widget.session.sessionId,
        widget.display.displayId,
      );
      if (!mounted) return;
      setState(() {
        regions = detected;
        if (selection == null && origin == null && hasCursor) {
          candidates = regionsAt(regions, cursor, bounds);
          candidateIndex = 0;
        }
      });
    } catch (_) {
      // Window suggestions and manual selection work even if Vision is unavailable.
    } finally {
      if (mounted) setState(() => detecting = false);
    }
  }

  void hover(Offset point) {
    if (exporting || selection != null || origin != null) return;
    setState(() {
      cursor = clamp(point);
      hasCursor = true;
      candidates = regionsAt(regions, cursor, bounds);
      candidateIndex = 0;
    });
    sample(cursor);
  }

  void confirmCandidate([Offset? point]) {
    if (exporting || selection != null || origin != null) return;
    // Taps can arrive without a hover (trackpad, touch, or freshly opened editor).
    if (point != null && (!hasCursor || (point - cursor).distance > 2)) {
      hover(point);
    }
    final region = candidate;
    if (region == null) return;
    setState(() {
      selection = pixelAlignedCrop(
        regionRect(region),
        bounds,
        widget.display.devicePixelRatio,
      );
      patch = null;
    });
    lock(true);
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
      updatePrivacyPreview();
    }
  }

  @override
  void dispose() {
    history.dispose();
    focus.dispose();
    super.dispose();
  }

  Offset clamp(Offset p) =>
      Offset(p.dx.clamp(0, bounds.width), p.dy.clamp(0, bounds.height));
  Future<void> lock(bool value) async {
    try {
      await widget.api.setSelectionLocked(value);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  void begin(DragStartDetails e) {
    if (exporting) return;
    final p = clamp(e.localPosition);
    if (selection == null) {
      setState(() {
        origin = p;
        candidates = [];
        patch = null;
      });
      lock(true);
    } else {
      final corners = [
        selection!.topLeft,
        selection!.topRight,
        selection!.bottomLeft,
        selection!.bottomRight,
      ];
      final corner = corners.indexWhere((c) => (c - p).distance <= 10);
      if (corner >= 0 ||
          (tool == AnnotationTool.move && selection!.contains(p))) {
        transformStart = selection;
        transformOrigin = p;
        resizeCorner = corner >= 0 ? corner : null;
      } else if (selection!.contains(p) && tool != AnnotationTool.text) {
        draft = [p];
      }
    }
  }

  void update(DragUpdateDetails e) {
    if (exporting) return;
    final p = clamp(e.localPosition);
    setState(() {
      cursor = p;
      if (transformStart != null) {
        final r = transformStart!;
        if (resizeCorner == null) {
          final delta = p - transformOrigin!;
          selection = r.shift(
            Offset(
              delta.dx.clamp(-r.left, bounds.width - r.right),
              delta.dy.clamp(-r.top, bounds.height - r.bottom),
            ),
          );
        } else {
          final opposite = [
            r.bottomRight,
            r.bottomLeft,
            r.topRight,
            r.topLeft,
          ][resizeCorner!];
          selection = Rect.fromPoints(opposite, p);
        }
      } else if (origin != null) {
        selection = Rect.fromPoints(origin!, p);
      } else if (draft.isNotEmpty) {
        draft.add(p);
      }
    });
  }

  void end(DragEndDetails e) {
    if (exporting) return;
    setState(() {
      if (transformStart != null) {
        selection = pixelAlignedCrop(
          selection!,
          bounds,
          widget.display.devicePixelRatio,
        );
        if (selection!.width < 2 || selection!.height < 2) {
          selection = transformStart;
        }
        transformStart = null;
        transformOrigin = null;
        resizeCorner = null;
      } else if (origin != null) {
        selection = pixelAlignedCrop(
          selection ?? Rect.zero,
          bounds,
          widget.display.devicePixelRatio,
        );
        if (selection!.width < 2 || selection!.height < 2) {
          selection = null;
          lock(false);
        }
        origin = null;
      } else if (draft.length > 1) {
        history.add(Annotation(tool: tool, points: draft, color: color));
      }
      draft = [];
    });
  }

  Future<void> sample(Offset point) async {
    cursor = point;
    if (sampling ||
        exporting ||
        DateTime.now().difference(lastSample).inMilliseconds < 45) {
      return;
    }
    sampling = true;
    lastSample = DateTime.now();
    try {
      final value = await widget.api.samplePixelPatch(
        widget.session.sessionId,
        widget.display.displayId,
        point.dx,
        point.dy,
        5,
      );
      if (mounted) setState(() => patch = value);
    } catch (_) {
      /* An expired session is handled by the session lifecycle. */
    } finally {
      sampling = false;
    }
  }

  Future<void> export(String action) async {
    final crop = selection;
    if (crop == null || crop.isEmpty || exporting) return;
    setState(() {
      exporting = true;
      error = null;
    });
    try {
      final vectors = history.items
          .where(
            (a) =>
                a.tool != AnnotationTool.mosaic &&
                a.tool != AnnotationTool.blur,
          )
          .toList();
      final overlay = vectors.isEmpty
          ? null
          : await renderOverlay(vectors, crop, widget.display.devicePixelRatio);
      final path = await widget.api.exportAnnotatedImage(
        ExportRequest(
          sessionId: widget.session.sessionId,
          displayId: widget.display.displayId,
          cropRectLogical: [crop.left, crop.top, crop.width, crop.height],
          devicePixelRatio: widget.display.devicePixelRatio,
          annotationOverlayPng: overlay,
          redactions: redactions,
          saveToFile: action == 'save',
          copyToClipboard: action == 'copy',
        ),
      );
      if (path != null && mounted) {
        await widget.onComplete(path, action, widget.display.devicePixelRatio);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is PlatformException ? e.message : e.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  void reset() {
    setState(() {
      selection = null;
      draft = [];
      origin = null;
      history.clear();
      candidates = hasCursor ? regionsAt(regions, cursor, bounds) : [];
      candidateIndex = 0;
    });
    lock(false);
  }

  KeyEventResult key(KeyEvent e) {
    if (e is! KeyDownEvent || exporting || editingText) {
      return KeyEventResult.ignored;
    }
    final ctrl =
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      widget.onCancel();
    } else if (e.logicalKey == LogicalKeyboardKey.tab && selection == null) {
      if (candidates.isNotEmpty) {
        setState(
          () => candidateIndex =
              (candidateIndex +
                  (HardwareKeyboard.instance.isShiftPressed ? -1 : 1)) %
              candidates.length,
        );
      }
    } else if (e.logicalKey == LogicalKeyboardKey.enter) {
      if (selection == null) {
        confirmCandidate();
      } else {
        ['scroll', 'mp4', 'mov', 'gif'].contains(selectedAction)
            ? startLive(selectedAction)
            : export(selectedAction);
      }
    } else if (ctrl && e.logicalKey == LogicalKeyboardKey.keyZ) {
      HardwareKeyboard.instance.isShiftPressed
          ? history.redo()
          : history.undo();
    } else if (ctrl && e.logicalKey == LogicalKeyboardKey.keyC) {
      export('copy');
    } else if (ctrl && e.logicalKey == LogicalKeyboardKey.keyS) {
      export('save');
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final crop = selection;
    final preview = crop == null && origin == null ? candidate : null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: focus,
        onKeyEvent: (_, e) => key(e),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: widget.display.logicalWidth,
              height: widget.display.logicalHeight,
              child: Texture(
                textureId: redactedTexture ?? widget.display.textureId,
                filterQuality: FilterQuality.none,
              ),
            ),
            Positioned.fill(
              child: MouseRegion(
                cursor: SystemMouseCursors.precise,
                onEnter: (e) => hover(e.localPosition),
                onHover: (e) => hover(e.localPosition),
                onExit: (_) {
                  if (selection == null && origin == null) {
                    setState(() {
                      candidates = [];
                      patch = null;
                      hasCursor = false;
                    });
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) => tap(e.localPosition),
                  dragStartBehavior: DragStartBehavior.down,
                  onPanStart: begin,
                  onPanUpdate: update,
                  onPanEnd: end,
                  onPanCancel: () {
                    if (origin != null) {
                      reset();
                    } else {
                      setState(() => draft = []);
                    }
                  },
                  child: CustomPaint(
                    painter: _EditorPainter(
                      selection:
                          crop ??
                          (preview == null ? null : regionRect(preview)),
                      preview: preview != null,
                      items: history.items,
                      draft: draft.length > 1
                          ? Annotation(tool: tool, points: draft, color: color)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
            if (crop != null)
              Positioned(
                left: crop.left.clamp(8, math.max(8, bounds.width - 180)),
                top: math.max(8, crop.top - 34),
                child: _pill(
                  Text(
                    '${(crop.width * widget.display.devicePixelRatio).round()} × ${(crop.height * widget.display.devicePixelRatio).round()} px',
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
            if (origin == null)
              Positioned(
                left: 12,
                right: 12,
                top: crop == null
                    ? null
                    : (crop.bottom + 12).clamp(
                        12,
                        math.max(12, bounds.height - 120),
                      ),
                bottom: crop == null ? 24 : null,
                child: Center(
                  child: Material(
                    color: const Color(0xFF202923),
                    elevation: 10,
                    borderRadius: BorderRadius.circular(13),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 2,
                        children: [
                          if (widget.caps.liveCapture == true &&
                              widget.display.displayId != 'image') ...[
                            button(
                              Icons.crop_free,
                              '区域截图',
                              () => setState(() => selectedAction = 'copy'),
                              selected: !liveSelection,
                            ),
                            button(
                              Icons.unfold_more,
                              '长截图',
                              () => chooseLiveMode('scroll'),
                              selected: selectedAction == 'scroll',
                            ),
                            button(
                              Icons.videocam_outlined,
                              '录屏',
                              () => chooseLiveMode('mp4'),
                              selected: selectedAction == 'mp4',
                            ),
                            button(
                              Icons.gif_box_outlined,
                              'GIF',
                              () => chooseLiveMode('gif'),
                              selected: selectedAction == 'gif',
                            ),
                          ],
                          if (!liveSelection) ...[
                            button(
                              Icons.crop_square,
                              '方框',
                              () => setState(
                                () => tool = AnnotationTool.rectangle,
                              ),
                              selected: tool == AnnotationTool.rectangle,
                            ),
                            button(
                              Icons.north_east,
                              '箭头',
                              () => setState(() => tool = AnnotationTool.arrow),
                              selected: tool == AnnotationTool.arrow,
                            ),
                            button(
                              Icons.edit_outlined,
                              '画笔',
                              () => setState(() => tool = AnnotationTool.pen),
                              selected: tool == AnnotationTool.pen,
                            ),
                            for (final entry in [
                              (AnnotationTool.move, Icons.open_with, '移动选区'),
                              (AnnotationTool.text, Icons.title, '文字标注'),
                              (AnnotationTool.mosaic, Icons.grid_on, '马赛克'),
                              (AnnotationTool.blur, Icons.blur_on, '模糊'),
                            ])
                              button(
                                entry.$2,
                                entry.$3,
                                () => setState(() => tool = entry.$1),
                                selected: tool == entry.$1,
                              ),
                            for (final c in [
                              const Color(0xFFFF665C),
                              const Color(0xFFFFD65C),
                              const Color(0xFF56BAEF),
                              Colors.white,
                            ])
                              Tooltip(
                                message: '标注颜色',
                                child: InkWell(
                                  onTap: exporting
                                      ? null
                                      : () => setState(() => color = c),
                                  child: Container(
                                    width: 21,
                                    height: 21,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: color == c
                                            ? const Color(0xFF80E3BA)
                                            : Colors.transparent,
                                        width: 3,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            button(
                              Icons.undo,
                              '撤销 ⌘Z',
                              history.canUndo ? history.undo : null,
                            ),
                            button(
                              Icons.redo,
                              '重做 ⌘⇧Z',
                              history.canRedo ? history.redo : null,
                            ),
                          ],
                          button(Icons.restart_alt, '重新框选', reset),
                          if (liveSelection)
                            button(
                              Icons.open_with,
                              '调整选区',
                              () => setState(() => tool = AnnotationTool.move),
                            ),
                          if (!liveSelection && widget.caps.ocr)
                            button(
                              Icons.text_fields,
                              '提取文字',
                              crop == null ? null : () => export('ocr'),
                            ),
                          if (!liveSelection && widget.caps.pin)
                            button(
                              Icons.push_pin_outlined,
                              '贴图',
                              crop == null ? null : () => export('pin'),
                            ),
                          if (!liveSelection)
                            button(
                              Icons.download_outlined,
                              '保存 PNG ⌘S',
                              crop == null ? null : () => export('save'),
                            ),
                          button(Icons.close, '取消 Esc', widget.onCancel),
                          const SizedBox(width: 5),
                          FilledButton.icon(
                            onPressed: exporting || crop == null
                                ? null
                                : () =>
                                      [
                                        'scroll',
                                        'mp4',
                                        'mov',
                                        'gif',
                                      ].contains(selectedAction)
                                      ? startLive(selectedAction)
                                      : export(selectedAction),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 15,
                              ),
                            ),
                            icon: exporting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.check, size: 17),
                            label: Text(switch (selectedAction) {
                              'scroll' => '开始自动长截图',
                              'mp4' || 'mov' || 'gif' => '开始录制',
                              'ocr' => '提取文字',
                              'pin' => '置顶',
                              _ => '复制',
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (patch != null && crop == null)
              Positioned(
                left: (cursor.dx + 22).clamp(
                  8,
                  math.max(8, bounds.width - 132),
                ),
                top: (cursor.dy + 22).clamp(
                  8,
                  math.max(8, bounds.height - 160),
                ),
                child: IgnorePointer(
                  child: _pill(
                    Column(
                      children: [
                        CustomPaint(
                          size: const Size(99, 99),
                          painter: _PixelPainter(patch!),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          patch!.centerHex,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (error != null)
              Positioned(
                bottom: 16,
                left: 24,
                right: 24,
                child: _pill(
                  Text(
                    error!,
                    style: const TextStyle(color: Color(0xFFFFB5A4)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget button(
    IconData icon,
    String tooltip,
    VoidCallback? action, {
    bool selected = false,
  }) => IconButton(
    tooltip: tooltip,
    onPressed: exporting ? null : action,
    icon: Icon(icon, size: 19),
    color: selected ? const Color(0xFF8AE1B7) : Colors.white,
    disabledColor: Colors.white24,
    style: selected
        ? IconButton.styleFrom(backgroundColor: Colors.white10)
        : null,
  );
  Widget _pill(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xED202923),
      borderRadius: BorderRadius.circular(9),
    ),
    child: child,
  );
}

class _TextAnnotationDialog extends StatefulWidget {
  const _TextAnnotationDialog();
  @override
  State<_TextAnnotationDialog> createState() => _TextAnnotationDialogState();
}

class _TextAnnotationDialogState extends State<_TextAnnotationDialog> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('添加文字'),
    content: TextField(
      controller: controller,
      autofocus: true,
      maxLength: 500,
      maxLines: 4,
      decoration: const InputDecoration(hintText: '输入标注文字'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: const Text('添加'),
      ),
    ],
  );
}

class _EditorPainter extends CustomPainter {
  _EditorPainter({
    required this.selection,
    required this.items,
    this.draft,
    this.preview = false,
  });
  final bool preview;
  final Rect? selection;
  final List<Annotation> items;
  final Annotation? draft;
  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()..addRect(Offset.zero & size);
    if (selection case final crop?) {
      shade.addRect(crop);
      shade.fillType = PathFillType.evenOdd;
    }
    canvas.drawPath(
      shade,
      Paint()..color = Colors.black.withValues(alpha: .42),
    );
    if (selection case final crop?) {
      canvas.save();
      canvas.clipRect(crop);
      for (final item in items) {
        item.paint(canvas);
      }
      draft?.paint(canvas);
      canvas.restore();
      canvas.drawRect(
        crop,
        Paint()
          ..color = const Color(0xFF75D7AB)
          ..style = PaintingStyle.stroke
          ..strokeWidth = preview ? 2 : 1,
      );
      if (!preview) {
        for (final p in [
          crop.topLeft,
          crop.topRight,
          crop.bottomLeft,
          crop.bottomRight,
        ]) {
          canvas.drawRect(
            Rect.fromCenter(center: p, width: 6, height: 6),
            Paint()..color = Colors.white,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EditorPainter oldDelegate) => true;
}

class _PixelPainter extends CustomPainter {
  _PixelPainter(this.patch);
  final PixelPatch patch;
  @override
  void paint(Canvas canvas, Size size) {
    final side = patch.sideLength, step = size.width / side;
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final i = (y * side + x) * 4;
        canvas.drawRect(
          Rect.fromLTWH(x * step, y * step, step, step),
          Paint()
            ..color = Color.fromARGB(
              255,
              patch.rgbaBytes[i],
              patch.rgbaBytes[i + 1],
              patch.rgbaBytes[i + 2],
            ),
        );
      }
    }
    final r = Rect.fromLTWH((side ~/ 2) * step, (side ~/ 2) * step, step, step);
    canvas.drawRect(
      r,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawRect(
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _PixelPainter oldDelegate) => true;
}
