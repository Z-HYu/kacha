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
  bool exporting = false, sampling = false;
  String? error;
  PixelPatch? patch;
  DateTime lastSample = DateTime(2000);
  Size get bounds =>
      Size(widget.display.logicalWidth, widget.display.logicalHeight);
  @override
  void initState() {
    super.initState();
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
    if (mounted) setState(() {});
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
    } else if (selection!.contains(p)) {
      draft = [p];
    }
  }

  void update(DragUpdateDetails e) {
    if (exporting) return;
    final p = clamp(e.localPosition);
    setState(() {
      cursor = p;
      if (origin != null) {
        selection = Rect.fromPoints(origin!, p);
      } else if (draft.isNotEmpty) {
        draft.add(p);
      }
    });
  }

  void end(DragEndDetails e) {
    if (exporting) return;
    setState(() {
      if (origin != null) {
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
      final overlay = history.items.isEmpty
          ? null
          : await renderOverlay(
              history.items,
              crop,
              widget.display.devicePixelRatio,
            );
      final path = await widget.api.exportAnnotatedImage(
        ExportRequest(
          sessionId: widget.session.sessionId,
          displayId: widget.display.displayId,
          cropRectLogical: [crop.left, crop.top, crop.width, crop.height],
          devicePixelRatio: widget.display.devicePixelRatio,
          annotationOverlayPng: overlay,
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
    if (e is! KeyDownEvent || exporting) return KeyEventResult.ignored;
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
        export(widget.initialAction);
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
            Positioned.fill(
              child: Texture(
                textureId: widget.display.textureId,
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
                  onTapUp: (e) => confirmCandidate(e.localPosition),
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
            if (crop == null)
              Positioned(
                top: 42,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: _pill(
                      Text(
                        preview == null
                            ? '${detecting ? '正在识别区块 · ' : ''}悬停自动选区 · 点击确认 · 拖动自由框选 · Esc 取消'
                            : '${regionLabel(preview)} · ${candidateIndex + 1}/${candidates.length} · 点击确认 · Tab 切换区块 · 拖动自由框选',
                        style: TextStyle(color: Colors.white, fontSize: 13),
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
            if (crop != null && origin == null)
              Positioned(
                left: 12,
                right: 12,
                top: (crop.bottom + 12).clamp(
                  12,
                  math.max(12, bounds.height - 120),
                ),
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
                          button(
                            Icons.crop_square,
                            '方框',
                            () =>
                                setState(() => tool = AnnotationTool.rectangle),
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
                          button(Icons.restart_alt, '重新框选', reset),
                          if (widget.caps.ocr)
                            button(
                              Icons.text_fields,
                              '提取文字',
                              () => export('ocr'),
                            ),
                          if (widget.caps.pin)
                            button(
                              Icons.push_pin_outlined,
                              '贴图',
                              () => export('pin'),
                            ),
                          button(
                            Icons.download_outlined,
                            '保存 PNG ⌘S',
                            () => export('save'),
                          ),
                          button(Icons.close, '取消 Esc', widget.onCancel),
                          const SizedBox(width: 5),
                          FilledButton.icon(
                            onPressed: exporting
                                ? null
                                : () => export(widget.initialAction),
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
                            label: Text(switch (widget.initialAction) {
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
