import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'capture_regions.dart';
import 'l10n.dart';
import 'tool_theme.dart';
import 'package:annotation_engine/annotation_engine.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

enum _ResizeHandle {
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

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
  final Future<void> Function(
    String path,
    String action,
    double scale,
    List<double>? pinBounds,
  )
  onComplete;
  @override
  State<CaptureEditor> createState() => _CaptureEditorState();
}

class _CaptureEditorState extends State<CaptureEditor> {
  static bool _savedSystemAudio = false;
  static bool _savedMicrophone = false;
  static int _savedFps = 30;
  static String _savedVideoMode = 'mp4';

  static const _colors = [
    Color(0xFFFF5A52),
    Color(0xFFFFD65C),
    Color(0xFF56BAEF),
    Color(0xFF4CD98B),
    Colors.white,
    Color(0xFF1E2422),
  ];
  static const _strokeWidths = [2.5, 3.5, 5.0];

  final history = AnnotationHistory();
  final focus = FocusNode();
  final textFocus = FocusNode();
  final textController = TextEditingController();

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

  /// Null means free selection-move mode (drag inside selection to move it).
  AnnotationTool? tool;
  double strokeWidth = 3.5;
  List<Offset> draft = [];
  Color color = _colors.first;
  bool exporting = false, sampling = false;
  Offset? inlineTextPos;
  bool get editingText => inlineTextPos != null;

  late String selectedAction;
  bool get isImageMode => widget.display.displayId == 'image';
  bool get liveSelection =>
      !isImageMode && ['scroll', 'mp4', 'mov', 'gif'].contains(selectedAction);

  bool recordAudio = _savedSystemAudio;
  bool recordMic = _savedMicrophone;
  int recordFps = _savedFps;

  Rect? transformStart;
  Offset? transformOrigin;
  _ResizeHandle? resizeHandle;
  bool draggingSelection = false;

  // Secondary selection, drag-move, and inline re-edit state for committed annotations.
  int? selectedAnnotationIndex;
  int? editingAnnotationIndex;
  int? draggingAnnotationIndex;
  Annotation? draggingAnnotationStart;
  Offset? draggingAnnotationOrigin;
  Annotation? draggingAnnotationPreview;
  DateTime? _lastTapTime;
  Offset? _lastTapPos;

  int? redactedTexture;
  int previewRevision = 0;

  String? error;
  PixelPatch? patch;
  String? copiedHex;
  Timer? _copiedHexTimer;
  DateTime lastSample = DateTime(2000);

  Size get bounds =>
      Size(widget.display.logicalWidth, widget.display.logicalHeight);

  static String _redactionKind(Annotation a) {
    if (a.tool == AnnotationTool.blur) {
      if (a.width <= 2.6) return 'blur:7';
      if (a.width >= 4.5) return 'blur:15';
      return 'blur';
    }
    if (a.width <= 2.6) return 'mosaic:8';
    if (a.width >= 4.5) return 'mosaic:18';
    return 'mosaic';
  }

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
          kind: _redactionKind(a),
        );
      })
      .toList();

  @override
  void initState() {
    super.initState();
    selectedAction = widget.initialAction;
    if (selectedAction == 'mp4' || selectedAction == 'mov') {
      _savedVideoMode = selectedAction;
    }
    history.addListener(_refresh);
    focus.requestFocus();
    if (isImageMode) {
      detecting = false;
      selection = Rect.fromLTWH(0, 0, bounds.width, bounds.height);
    } else {
      regions = widget.display.regions ?? [];
      loadRegions();
    }
  }

  @override
  void dispose() {
    _copiedHexTimer?.cancel();
    history.dispose();
    focus.dispose();
    textFocus.dispose();
    textController.dispose();
    super.dispose();
  }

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
      if (mounted) {
        setState(() => error = AppStrings.of(context).privacyPreviewFailed);
      }
    }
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

  int? _hitTestAnnotation(Offset point) {
    final items = history.items;
    for (var i = items.length - 1; i >= 0; i--) {
      if (items[i].hitTest(point)) return i;
    }
    return null;
  }

  void _deleteSelectedAnnotation() {
    final idx = selectedAnnotationIndex;
    if (idx == null || idx < 0 || idx >= history.items.length) return;
    setState(() => selectedAnnotationIndex = null);
    history.removeAt(idx);
  }

  void _updateSelectedStyle({Color? nextColor, double? nextWidth}) {
    final idx = selectedAnnotationIndex;
    if (idx == null || idx < 0 || idx >= history.items.length) return;
    final current = history.items[idx];
    if (current.tool == AnnotationTool.mosaic ||
        current.tool == AnnotationTool.blur) {
      if (nextWidth != null) {
        history.replaceAt(idx, current.copyWith(width: nextWidth));
      }
      return;
    }
    history.replaceAt(
      idx,
      current.copyWith(color: nextColor, width: nextWidth),
    );
  }

  void _commitInlineText({bool refocusEditor = true}) {
    final pos = inlineTextPos;
    if (pos == null) return;
    final editIdx = editingAnnotationIndex;
    final value = textController.text.trimRight();
    setState(() {
      inlineTextPos = null;
      editingAnnotationIndex = null;
      textController.clear();
    });
    if (editIdx != null && editIdx >= 0 && editIdx < history.items.length) {
      if (value.trim().isEmpty) {
        setState(() => selectedAnnotationIndex = null);
        history.removeAt(editIdx);
      } else {
        history.replaceAt(
          editIdx,
          history.items[editIdx].copyWith(
            points: [pos],
            text: value,
            color: color,
            width: strokeWidth,
          ),
        );
        setState(() => selectedAnnotationIndex = editIdx);
      }
    } else if (value.trim().isNotEmpty) {
      history.add(
        Annotation(
          tool: AnnotationTool.text,
          points: [pos],
          text: value,
          color: color,
          width: strokeWidth,
        ),
      );
      setState(() => selectedAnnotationIndex = history.items.length - 1);
    }
    if (refocusEditor && mounted) focus.requestFocus();
  }

  void _cancelInlineText() {
    if (inlineTextPos == null) return;
    setState(() {
      inlineTextPos = null;
      editingAnnotationIndex = null;
      textController.clear();
    });
    focus.requestFocus();
  }

  void _startInlineText(Offset point, {int? editIndex}) {
    final crop = selection;
    if (crop == null) return;
    if (editIndex != null &&
        editIndex >= 0 &&
        editIndex < history.items.length) {
      final item = history.items[editIndex];
      setState(() {
        editingAnnotationIndex = editIndex;
        selectedAnnotationIndex = editIndex;
        inlineTextPos = item.points.first;
        color = item.color;
        strokeWidth = item.width;
        textController.text = item.text;
        textController.selection = TextSelection.collapsed(
          offset: item.text.length,
        );
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && inlineTextPos != null) textFocus.requestFocus();
      });
      return;
    }
    if (!crop.contains(point)) return;
    final clamped = Offset(
      point.dx.clamp(crop.left + 4, math.max(crop.left + 4, crop.right - 32)),
      point.dy.clamp(crop.top + 4, math.max(crop.top + 4, crop.bottom - 24)),
    );
    setState(() {
      editingAnnotationIndex = null;
      selectedAnnotationIndex = null;
      inlineTextPos = clamped;
      textController.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && inlineTextPos != null) textFocus.requestFocus();
    });
  }

  void tap(Offset point) {
    if (exporting) return;
    if (editingText) {
      // Clicking outside commits the active inline text cleanly without spawning
      // another empty box on the same click.
      _commitInlineText();
      return;
    }
    if (selection == null) {
      confirmCandidate(point);
      return;
    }
    if (liveSelection) return;

    final now = DateTime.now();
    final isDoubleTap =
        _lastTapTime != null &&
        _lastTapPos != null &&
        now.difference(_lastTapTime!).inMilliseconds <= 360 &&
        (point - _lastTapPos!).distance <= 12;
    _lastTapTime = now;
    _lastTapPos = point;

    final hit = _hitTestAnnotation(point);
    if (tool == AnnotationTool.text) {
      if (hit != null && history.items[hit].tool == AnnotationTool.text) {
        _startInlineText(point, editIndex: hit);
      } else if (selection!.contains(point)) {
        _startInlineText(point);
      }
      return;
    }

    if (tool == null || tool == AnnotationTool.move) {
      if (hit != null) {
        final item = history.items[hit];
        if (isDoubleTap && item.tool == AnnotationTool.text) {
          _startInlineText(point, editIndex: hit);
        } else {
          setState(() {
            selectedAnnotationIndex = hit;
            if (item.tool != AnnotationTool.mosaic &&
                item.tool != AnnotationTool.blur) {
              color = item.color;
              strokeWidth = item.width;
            }
          });
          focus.requestFocus();
        }
      } else if (selectedAnnotationIndex != null) {
        setState(() => selectedAnnotationIndex = null);
      }
    }
  }

  void secondaryTap(Offset point) {
    if (exporting) return;
    if (editingText) {
      _cancelInlineText();
      return;
    }
    if (selection != null && !isImageMode) {
      reset();
    } else {
      widget.onCancel();
    }
  }

  void chooseMode(String mode) {
    if (editingText) _commitInlineText();
    setState(() {
      if (mode == 'mp4' || mode == 'mov') {
        _savedVideoMode = mode;
      }
      selectedAction = mode;
      error = null;
      if (liveSelection) {
        tool = null;
      }
    });
  }

  void selectTool(AnnotationTool next) {
    if (editingText && next != AnnotationTool.text) {
      _commitInlineText();
    }
    setState(() {
      if (next == AnnotationTool.move) {
        tool = tool == AnnotationTool.move ? null : AnnotationTool.move;
      } else {
        tool = tool == next ? null : next;
        if (tool != null) selectedAnnotationIndex = null;
      }
    });
  }

  Future<void> startLive(String mode) async {
    if (selection == null || exporting) return;
    if (editingText) _commitInlineText(refocusEditor: false);
    final actualMode = (mode == 'mp4' || mode == 'mov')
        ? (Platform.isMacOS ? _savedVideoMode : 'mp4')
        : mode;
    setState(() {
      exporting = true;
      error = null;
    });
    final r = selection!;
    try {
      await widget.api.startLiveCapture(
        LiveCaptureConfig(
          sessionId: widget.session.sessionId,
          displayId: widget.display.displayId,
          rect: [r.left, r.top, r.width, r.height],
          mode: actualMode,
          systemAudio: (actualMode == 'mp4' || actualMode == 'mov')
              ? recordAudio
              : false,
          microphone: (actualMode == 'mp4' || actualMode == 'mov')
              ? recordMic
              : false,
          fps: (actualMode == 'mp4' || actualMode == 'mov') ? recordFps : 30,
        ),
      );
    } catch (e) {
      if (mounted) {
        if (e is PlatformException && e.code == 'auto-scroll-permission') {
          setState(() => exporting = false);
          final s = AppStrings.of(context);
          await showToolDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(s.allowAutoScrollTitle),
              content: Text(s.allowAutoScrollBody),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(s.cancel),
                ),
                FilledButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    final api = widget.api;
                    await widget.onCancel();
                    try {
                      await api.requestAutoScrollAccess();
                      await api.showPermissionDragHelper('accessibility');
                    } on PlatformException catch (err) {
                      debugPrint(
                        'Unable to open auto-scroll access: ${err.code}',
                      );
                    }
                  },
                  child: Text(s.goGrant),
                ),
              ],
            ),
          );
          if (!mounted) return;
          setState(() => error = e.message);
          return;
        }
        setState(() {
          error = e is PlatformException ? e.message : e.toString();
          exporting = false;
        });
      }
    }
  }

  void hover(Offset point) {
    if (exporting) return;
    final p = clamp(point);
    if (selection == null && origin == null) {
      setState(() {
        cursor = p;
        hasCursor = true;
        candidates = regionsAt(regions, cursor, bounds);
        candidateIndex = 0;
      });
      sample(cursor);
    } else if (cursor != p) {
      setState(() {
        cursor = p;
        hasCursor = true;
      });
    }
  }

  void confirmCandidate([Offset? point]) {
    if (exporting || selection != null || origin != null) return;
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
      copiedHex = null;
    });
    lock(true);
  }

  void _refresh() {
    if (mounted) {
      if (selectedAnnotationIndex != null &&
          selectedAnnotationIndex! >= history.items.length) {
        selectedAnnotationIndex = null;
      }
      setState(() {});
      updatePrivacyPreview();
    }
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

  _ResizeHandle? _hitTestHandle(Rect crop, Offset p) {
    const cornerRadius = 11.0;
    const edgeTolerance = 8.0;
    if ((crop.topLeft - p).distance <= cornerRadius) {
      return _ResizeHandle.topLeft;
    }
    if ((crop.topRight - p).distance <= cornerRadius) {
      return _ResizeHandle.topRight;
    }
    if ((crop.bottomLeft - p).distance <= cornerRadius) {
      return _ResizeHandle.bottomLeft;
    }
    if ((crop.bottomRight - p).distance <= cornerRadius) {
      return _ResizeHandle.bottomRight;
    }
    if (p.dx >= crop.left &&
        p.dx <= crop.right &&
        (p.dy - crop.top).abs() <= edgeTolerance) {
      return _ResizeHandle.top;
    }
    if (p.dx >= crop.left &&
        p.dx <= crop.right &&
        (p.dy - crop.bottom).abs() <= edgeTolerance) {
      return _ResizeHandle.bottom;
    }
    if (p.dy >= crop.top &&
        p.dy <= crop.bottom &&
        (p.dx - crop.left).abs() <= edgeTolerance) {
      return _ResizeHandle.left;
    }
    if (p.dy >= crop.top &&
        p.dy <= crop.bottom &&
        (p.dx - crop.right).abs() <= edgeTolerance) {
      return _ResizeHandle.right;
    }
    return null;
  }

  MouseCursor _cursorFor(Offset p) {
    final crop = selection;
    if (crop == null || origin != null) return SystemMouseCursors.precise;
    if (draggingSelection || draggingAnnotationIndex != null) {
      return SystemMouseCursors.grabbing;
    }
    final activeHandle = resizeHandle ?? _hitTestHandle(crop, p);
    if (activeHandle != null) {
      return switch (activeHandle) {
        _ResizeHandle.topLeft ||
        _ResizeHandle.bottomRight => SystemMouseCursors.resizeUpLeftDownRight,
        _ResizeHandle.topRight ||
        _ResizeHandle.bottomLeft => SystemMouseCursors.resizeUpRightDownLeft,
        _ResizeHandle.top ||
        _ResizeHandle.bottom => SystemMouseCursors.resizeUpDown,
        _ResizeHandle.left ||
        _ResizeHandle.right => SystemMouseCursors.resizeLeftRight,
      };
    }
    if (crop.contains(p)) {
      if (!liveSelection && (tool == null || tool == AnnotationTool.move)) {
        if (_hitTestAnnotation(p) != null) return SystemMouseCursors.move;
        return SystemMouseCursors.grab;
      }
      if (liveSelection) return SystemMouseCursors.grab;
      if (tool == AnnotationTool.text) {
        final hit = _hitTestAnnotation(p);
        if (hit != null && history.items[hit].tool == AnnotationTool.text) {
          return SystemMouseCursors.move;
        }
        return SystemMouseCursors.text;
      }
    }
    return SystemMouseCursors.precise;
  }

  void begin(DragStartDetails e) {
    if (exporting) return;
    if (editingText) _commitInlineText();
    final p = clamp(e.localPosition);
    if (selection == null) {
      setState(() {
        origin = p;
        candidates = [];
        patch = null;
        copiedHex = null;
      });
      lock(true);
      return;
    }
    final crop = selection!;
    final handle = _hitTestHandle(crop, p);
    if (handle != null) {
      setState(() {
        transformStart = crop;
        transformOrigin = p;
        resizeHandle = handle;
      });
      return;
    }
    final isMoveMode =
        liveSelection || tool == null || tool == AnnotationTool.move;
    if (crop.contains(p)) {
      if (isMoveMode) {
        if (!liveSelection) {
          int? hit = _hitTestAnnotation(p);
          if (hit == null &&
              selectedAnnotationIndex != null &&
              selectedAnnotationIndex! < history.items.length &&
              history.items[selectedAnnotationIndex!]
                  .bounds()
                  .inflate(6)
                  .contains(p)) {
            hit = selectedAnnotationIndex;
          }
          if (hit != null) {
            final target = history.items[hit];
            setState(() {
              selectedAnnotationIndex = hit;
              draggingAnnotationIndex = hit;
              draggingAnnotationStart = target;
              draggingAnnotationOrigin = p;
              draggingAnnotationPreview = target;
            });
            return;
          }
        }
        setState(() {
          selectedAnnotationIndex = null;
          transformStart = crop;
          transformOrigin = p;
          resizeHandle = null;
          draggingSelection = true;
        });
      } else if (tool == AnnotationTool.text && !liveSelection) {
        // Allow dragging an existing text annotation directly while in text tool.
        final hit = _hitTestAnnotation(p);
        if (hit != null && history.items[hit].tool == AnnotationTool.text) {
          final target = history.items[hit];
          setState(() {
            selectedAnnotationIndex = hit;
            draggingAnnotationIndex = hit;
            draggingAnnotationStart = target;
            draggingAnnotationOrigin = p;
            draggingAnnotationPreview = target;
          });
        }
      } else if (tool != AnnotationTool.text) {
        setState(() {
          selectedAnnotationIndex = null;
          draft = [p];
        });
      }
    } else if (!isImageMode && history.items.isEmpty) {
      // Allow starting a fresh drag selection directly outside when unannotated.
      setState(() {
        selection = null;
        origin = p;
        candidates = [];
      });
    }
  }

  void update(DragUpdateDetails e) {
    if (exporting) return;
    final p = clamp(e.localPosition);
    setState(() {
      cursor = p;
      if (draggingAnnotationIndex != null &&
          draggingAnnotationStart != null &&
          draggingAnnotationOrigin != null) {
        final delta = p - draggingAnnotationOrigin!;
        draggingAnnotationPreview = draggingAnnotationStart!.translated(delta);
      } else if (transformStart != null) {
        final r = transformStart!;
        final handle = resizeHandle;
        if (handle == null) {
          final delta = p - transformOrigin!;
          selection = r.shift(
            Offset(
              delta.dx.clamp(-r.left, bounds.width - r.right),
              delta.dy.clamp(-r.top, bounds.height - r.bottom),
            ),
          );
        } else {
          selection = switch (handle) {
            _ResizeHandle.topLeft => Rect.fromPoints(r.bottomRight, p),
            _ResizeHandle.topRight => Rect.fromPoints(r.bottomLeft, p),
            _ResizeHandle.bottomLeft => Rect.fromPoints(r.topRight, p),
            _ResizeHandle.bottomRight => Rect.fromPoints(r.topLeft, p),
            _ResizeHandle.top => Rect.fromPoints(
              Offset(r.left, r.bottom),
              Offset(r.right, p.dy),
            ),
            _ResizeHandle.bottom => Rect.fromPoints(
              Offset(r.left, r.top),
              Offset(r.right, p.dy),
            ),
            _ResizeHandle.left => Rect.fromPoints(
              Offset(r.right, r.top),
              Offset(p.dx, r.bottom),
            ),
            _ResizeHandle.right => Rect.fromPoints(
              Offset(r.left, r.top),
              Offset(p.dx, r.bottom),
            ),
          };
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
    if (draggingAnnotationIndex != null) {
      final idx = draggingAnnotationIndex!;
      final moved = draggingAnnotationPreview;
      final start = draggingAnnotationStart;
      setState(() {
        draggingAnnotationIndex = null;
        draggingAnnotationStart = null;
        draggingAnnotationOrigin = null;
        draggingAnnotationPreview = null;
      });
      if (moved != null &&
          start != null &&
          moved.points.first != start.points.first) {
        history.replaceAt(idx, moved);
      }
      return;
    }
    setState(() {
      draggingSelection = false;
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
        resizeHandle = null;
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
      } else if (draft.length > 1 && tool != null) {
        history.add(
          Annotation(
            tool: tool!,
            points: draft,
            color: color,
            width: strokeWidth,
          ),
        );
      }
      draft = [];
    });
  }

  Future<void> sample(Offset point) async {
    cursor = point;
    if (isImageMode ||
        sampling ||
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
    if (editingText) _commitInlineText(refocusEditor: false);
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
        final pinBounds = isImageMode
            ? null
            : [
                widget.display.logicalX,
                widget.display.logicalY,
                widget.display.logicalWidth,
                widget.display.logicalHeight,
                crop.left,
                crop.top,
                crop.width,
                crop.height,
              ];
        await widget.onComplete(
          path,
          action,
          widget.display.devicePixelRatio,
          pinBounds,
        );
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
    if (editingText) _cancelInlineText();
    selectedAnnotationIndex = null;
    draggingAnnotationIndex = null;
    draggingAnnotationPreview = null;
    if (isImageMode) {
      setState(() {
        selection = Rect.fromLTWH(0, 0, bounds.width, bounds.height);
        draft = [];
        history.clear();
        tool = null;
      });
      return;
    }
    setState(() {
      selection = null;
      draft = [];
      origin = null;
      tool = null;
      history.clear();
      candidates = hasCursor ? regionsAt(regions, cursor, bounds) : [];
      candidateIndex = 0;
    });
    lock(false);
  }

  void _copyHoverHex() {
    final hex = patch?.centerHex;
    if (hex == null) return;
    Clipboard.setData(ClipboardData(text: hex));
    _copiedHexTimer?.cancel();
    setState(() => copiedHex = hex);
    _copiedHexTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => copiedHex = null);
    });
  }

  KeyEventResult key(KeyEvent e) {
    if (e is! KeyDownEvent || exporting) {
      return KeyEventResult.ignored;
    }
    if (editingText) {
      final ctrl =
          HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed;
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        _cancelInlineText();
        return KeyEventResult.handled;
      }
      if (ctrl && e.logicalKey == LogicalKeyboardKey.enter) {
        _commitInlineText();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final ctrl =
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      widget.onCancel();
    } else if ((e.logicalKey == LogicalKeyboardKey.delete ||
            e.logicalKey == LogicalKeyboardKey.backspace) &&
        selectedAnnotationIndex != null) {
      _deleteSelectedAnnotation();
    } else if (e.logicalKey == LogicalKeyboardKey.tab && selection == null) {
      if (candidates.isNotEmpty) {
        setState(
          () => candidateIndex =
              (candidateIndex +
                  (HardwareKeyboard.instance.isShiftPressed ? -1 : 1)) %
              candidates.length,
        );
      }
    } else if (selection == null &&
        !ctrl &&
        e.logicalKey == LogicalKeyboardKey.keyC &&
        patch != null) {
      _copyHoverHex();
    } else if (e.logicalKey == LogicalKeyboardKey.enter) {
      if (selection == null) {
        confirmCandidate();
      } else {
        liveSelection ? startLive(selectedAction) : export(selectedAction);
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

  Widget _buildCanvasStack(Rect? crop, CaptureRegion? preview) {
    final activeDraft = draft.length > 1 && tool != null
        ? Annotation(
            tool: tool!,
            points: draft,
            color: color,
            width: strokeWidth,
          )
        : null;
    final inlinePos = inlineTextPos;
    return SizedBox(
      width: bounds.width,
      height: bounds.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Texture(
              textureId: redactedTexture ?? widget.display.textureId,
              filterQuality: FilterQuality.medium,
            ),
          ),
          Positioned.fill(
            child: MouseRegion(
              cursor: _cursorFor(cursor),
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
                onSecondaryTapUp: (e) => secondaryTap(e.localPosition),
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: begin,
                onPanUpdate: update,
                onPanEnd: end,
                onPanCancel: () {
                  if (origin != null) {
                    reset();
                  } else {
                    setState(() {
                      draft = [];
                      draggingSelection = false;
                      draggingAnnotationIndex = null;
                      draggingAnnotationStart = null;
                      draggingAnnotationOrigin = null;
                      draggingAnnotationPreview = null;
                      transformStart = null;
                      resizeHandle = null;
                    });
                  }
                },
                child: CustomPaint(
                  painter: _EditorPainter(
                    selection:
                        crop ?? (preview == null ? null : regionRect(preview)),
                    preview: preview != null,
                    items: history.items,
                    draft: activeDraft,
                    isImageMode: isImageMode,
                    selectedIndex: selectedAnnotationIndex,
                    hiddenIndex: editingAnnotationIndex,
                    draggingIndex: draggingAnnotationIndex,
                    draggingPreview: draggingAnnotationPreview,
                  ),
                ),
              ),
            ),
          ),
          if (inlinePos != null && crop != null)
            Positioned(
              left: inlinePos.dx - 23,
              top: inlinePos.dy - 5,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: 128,
                  maxWidth: math.max(138, crop.right - inlinePos.dx + 22),
                ),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    border: Border.all(color: ToolStyle.accent, width: 1.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (details) {
                            setState(() {
                              final next = inlineTextPos! + details.delta;
                              inlineTextPos = Offset(
                                next.dx.clamp(
                                  crop.left + 4,
                                  math.max(crop.left + 4, crop.right - 32),
                                ),
                                next.dy.clamp(
                                  crop.top + 4,
                                  math.max(crop.top + 4, crop.bottom - 24),
                                ),
                              );
                            });
                          },
                          child: SizedBox(
                            width: 18,
                            height: 22,
                            child: Tooltip(
                              message: AppStrings.of(context).dragPosition,
                              child: const Icon(
                                Icons.drag_indicator,
                                size: 15,
                                color: ToolStyle.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Flexible(
                        child: IntrinsicWidth(
                          child: TextField(
                            controller: textController,
                            focusNode: textFocus,
                            autofocus: true,
                            minLines: 1,
                            maxLines: 6,
                            maxLength: 500,
                            style: TextStyle(
                              color: color,
                              fontSize: strokeWidth * 6,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                            cursorColor: ToolStyle.accent,
                            decoration: InputDecoration(
                              isDense: true,
                              counterText: '',
                              filled: false,
                              hintText: AppStrings.of(context).inlineTextHint,
                              hintStyle: TextStyle(
                                color: color.withValues(alpha: 0.55),
                                fontSize: strokeWidth * 6,
                                fontWeight: FontWeight.w500,
                              ),
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: _commitInlineText,
                        borderRadius: BorderRadius.circular(4),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(
                            Icons.check,
                            size: 15,
                            color: ToolStyle.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildToolbar(Rect? crop, AppStrings s) {
    final isVideoMode = selectedAction == 'mp4' || selectedAction == 'mov';
    final isPreSelection = crop == null;
    final showModes = !isImageMode && widget.caps.liveCapture == true;

    return Material(
      color: ToolStyle.surface.withValues(alpha: 0.96),
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ToolStyle.radius),
        side: const BorderSide(color: ToolStyle.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 2,
          runSpacing: 4,
          children: [
            if (showModes) ...[
              _modeChip(
                Icons.crop_free,
                s.modeRegion,
                selected: !liveSelection,
                compact: !isPreSelection,
                onTap: () => chooseMode('copy'),
              ),
              _modeChip(
                Icons.unfold_more,
                s.modeScroll,
                selected: selectedAction == 'scroll',
                compact: !isPreSelection,
                onTap: () => chooseMode('scroll'),
              ),
              _modeChip(
                Icons.videocam_outlined,
                s.modeRecord,
                selected: isVideoMode,
                compact: !isPreSelection,
                onTap: () =>
                    chooseMode(Platform.isMacOS ? _savedVideoMode : 'mp4'),
              ),
              _modeChip(
                Icons.gif_box_outlined,
                s.modeGif,
                selected: selectedAction == 'gif',
                compact: !isPreSelection,
                onTap: () => chooseMode('gif'),
              ),
            ],

            // Before selection: only keep capture/scroll/record/GIF + cancel.
            if (isPreSelection) ...[
              if (showModes) _divider(),
              button(Icons.close, s.cancelEsc, widget.onCancel),
            ],

            // After selection: screenshot editing tools & actions.
            if (!isPreSelection && !liveSelection) ...[
              if (showModes) _divider(),
              button(
                Icons.open_with,
                s.toolMove,
                () => selectTool(AnnotationTool.move),
                selected: tool == null || tool == AnnotationTool.move,
              ),
              button(
                Icons.crop_square,
                s.toolRect,
                () => selectTool(AnnotationTool.rectangle),
                selected: tool == AnnotationTool.rectangle,
              ),
              button(
                Icons.north_east,
                s.toolArrow,
                () => selectTool(AnnotationTool.arrow),
                selected: tool == AnnotationTool.arrow,
              ),
              button(
                Icons.edit_outlined,
                s.toolPen,
                () => selectTool(AnnotationTool.pen),
                selected: tool == AnnotationTool.pen,
              ),
              button(
                Icons.title,
                s.toolText,
                () => selectTool(AnnotationTool.text),
                selected: tool == AnnotationTool.text,
              ),
              button(
                Icons.grid_on,
                s.toolMosaic,
                () => selectTool(AnnotationTool.mosaic),
                selected: tool == AnnotationTool.mosaic,
              ),
              button(
                Icons.blur_on,
                s.toolBlur,
                () => selectTool(AnnotationTool.blur),
                selected: tool == AnnotationTool.blur,
              ),
              _divider(),
              for (var i = 0; i < _strokeWidths.length; i++)
                Tooltip(
                  message: s.strokeLabels[i],
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: exporting
                        ? null
                        : () {
                            setState(() => strokeWidth = _strokeWidths[i]);
                            if (!editingText &&
                                selectedAnnotationIndex != null) {
                              _updateSelectedStyle(nextWidth: _strokeWidths[i]);
                            }
                          },
                    child: Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: strokeWidth == _strokeWidths[i]
                            ? Colors.white12
                            : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Container(
                        width: 5.0 + i * 3,
                        height: 5.0 + i * 3,
                        decoration: BoxDecoration(
                          color: strokeWidth == _strokeWidths[i]
                              ? ToolStyle.accent
                              : Colors.white70,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 2),
              for (final c in _colors)
                Tooltip(
                  message: s.toolColor,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: exporting
                        ? null
                        : () {
                            setState(() => color = c);
                            if (!editingText &&
                                selectedAnnotationIndex != null) {
                              _updateSelectedStyle(nextColor: c);
                            }
                          },
                    child: Container(
                      width: 19,
                      height: 19,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color == c ? ToolStyle.accent : Colors.white30,
                          width: color == c ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              _divider(),
              if (selectedAnnotationIndex != null)
                button(
                  Icons.delete_outline,
                  s.deleteSelected,
                  _deleteSelectedAnnotation,
                ),
              button(Icons.undo, s.undo, history.canUndo ? history.undo : null),
              button(Icons.redo, s.redo, history.canRedo ? history.redo : null),
              button(
                Icons.restart_alt,
                isImageMode ? s.clearAnnotations : s.reselect,
                reset,
              ),
              _divider(),
              if (widget.caps.ocr)
                button(Icons.text_fields, s.actionOcr, () => export('ocr')),
              if (widget.caps.settings == true)
                button(
                  Icons.auto_awesome_outlined,
                  s.actionAskAi,
                  () => export('ai'),
                ),
              if (widget.caps.pin)
                button(
                  Icons.push_pin_outlined,
                  s.actionPin,
                  () => export('pin'),
                ),
              button(
                Icons.download_outlined,
                s.actionSavePng,
                () => export('save'),
              ),
              button(Icons.close, s.cancelEsc, widget.onCancel),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: exporting ? null : () => export(selectedAction),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                icon: exporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check, size: 17),
                label: Text(switch (selectedAction) {
                  'ocr' => s.actionOcr,
                  'pin' => s.primaryPin,
                  'ai' => s.actionAskAi,
                  'save' => s.primarySave,
                  _ => s.copy,
                }),
              ),
            ],

            // After selection: scroll / recording inline options & start button.
            if (!isPreSelection && liveSelection) ...[
              _divider(),
              if (isVideoMode) ...[
                _optionToggle(
                  Icons.volume_up_outlined,
                  s.optSystemAudio,
                  recordAudio,
                  () => setState(() {
                    recordAudio = !recordAudio;
                    _savedSystemAudio = recordAudio;
                  }),
                ),
                _optionToggle(
                  Icons.mic_none_outlined,
                  s.optMicrophone,
                  recordMic,
                  () => setState(() {
                    recordMic = !recordMic;
                    _savedMicrophone = recordMic;
                  }),
                ),
                _optionToggle(
                  Icons.speed,
                  '60fps',
                  recordFps == 60,
                  () => setState(() {
                    recordFps = recordFps == 60 ? 30 : 60;
                    _savedFps = recordFps;
                  }),
                ),
                if (Platform.isMacOS)
                  _optionToggle(
                    Icons.movie_outlined,
                    _savedVideoMode.toUpperCase(),
                    _savedVideoMode == 'mov',
                    () => setState(() {
                      _savedVideoMode = _savedVideoMode == 'mp4'
                          ? 'mov'
                          : 'mp4';
                      selectedAction = _savedVideoMode;
                    }),
                  ),
                _divider(),
              ],
              button(Icons.restart_alt, s.reselect, reset),
              button(Icons.close, s.cancelEsc, widget.onCancel),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: exporting ? null : () => startLive(selectedAction),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                icon: exporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        selectedAction == 'scroll'
                            ? Icons.unfold_more
                            : Icons.fiber_manual_record,
                        size: 16,
                      ),
                label: Text(
                  selectedAction == 'scroll'
                      ? s.startAutoScroll
                      : s.startRecording,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _modeChip(
    IconData icon,
    String label, {
    required bool selected,
    required bool compact,
    required VoidCallback onTap,
  }) {
    if (compact) {
      return button(icon, label, onTap, selected: selected);
    }
    return InkWell(
      onTap: exporting ? null : onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? Colors.white12 : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected
                ? ToolStyle.accent.withValues(alpha: 0.65)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 17,
              color: selected ? ToolStyle.accent : Colors.white,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? ToolStyle.accent : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _optionToggle(
    IconData icon,
    String label,
    bool active,
    VoidCallback onTap,
  ) => InkWell(
    onTap: exporting ? null : onTap,
    borderRadius: BorderRadius.circular(8),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: active
            ? ToolStyle.primary.withValues(alpha: 0.45)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: active
              ? ToolStyle.accent.withValues(alpha: 0.6)
              : ToolStyle.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 15,
            color: active ? ToolStyle.accent : ToolStyle.secondary,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: active ? Colors.white : ToolStyle.secondary,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _divider() => Container(
    width: 1,
    height: 20,
    margin: const EdgeInsets.symmetric(horizontal: 4),
    color: ToolStyle.border,
  );

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final crop = selection;
    final preview = crop == null && origin == null ? candidate : null;
    final activeRect = crop ?? (preview == null ? null : regionRect(preview));

    return Scaffold(
      backgroundColor: isImageMode ? const Color(0xFF151B17) : Colors.black,
      body: Focus(
        focusNode: focus,
        onKeyEvent: (_, e) => key(e),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = Size(constraints.maxWidth, constraints.maxHeight);
            final scrollableImage =
                isImageMode &&
                (bounds.height > viewport.height - 96 ||
                    bounds.width > viewport.width - 32);

            double? toolbarTop;
            double? toolbarBottom;
            if (isImageMode || crop == null) {
              toolbarBottom = 20;
            } else {
              const estimatedToolbarHeight = 64.0;
              final below = crop.bottom + 12;
              final above = crop.top - estimatedToolbarHeight - 12;
              if (below + estimatedToolbarHeight <= viewport.height - 8) {
                toolbarTop = below;
              } else if (above >= 8) {
                toolbarTop = above;
              } else {
                toolbarBottom = 18;
              }
            }

            return Stack(
              children: [
                if (isImageMode)
                  Positioned.fill(
                    child: scrollableImage
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 42, 16, 108),
                            child: Center(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: _buildCanvasStack(crop, preview),
                              ),
                            ),
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 72),
                              child: _buildCanvasStack(crop, preview),
                            ),
                          ),
                  )
                else
                  Positioned(
                    left: 0,
                    top: 0,
                    width: bounds.width,
                    height: bounds.height,
                    child: _buildCanvasStack(crop, preview),
                  ),

                // Dimension / region hint pill.
                if (activeRect != null)
                  Positioned(
                    left: isImageMode
                        ? 16
                        : activeRect.left.clamp(
                            8,
                            math.max(8, viewport.width - 240),
                          ),
                    top: isImageMode
                        ? 10
                        : (activeRect.top >= 38
                              ? activeRect.top - 32
                              : activeRect.top + 8),
                    child: IgnorePointer(
                      child: _pill(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (preview != null) ...[
                              Text(
                                s.regionLabel(preview.kind),
                                style: const TextStyle(
                                  color: ToolStyle.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Text(
                                ' · ',
                                style: TextStyle(
                                  color: ToolStyle.secondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                            Text(
                              '${(activeRect.width * widget.display.devicePixelRatio).round()} × ${(activeRect.height * widget.display.devicePixelRatio).round()} px',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                            if (preview != null && candidates.length > 1)
                              Text(
                                s.tabSwitchHint,
                                style: const TextStyle(
                                  color: ToolStyle.secondary,
                                  fontSize: 10,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Main toolbar.
                if (origin == null)
                  Positioned(
                    left: 12,
                    right: 12,
                    top: toolbarTop,
                    bottom: toolbarBottom,
                    child: Center(child: _buildToolbar(crop, s)),
                  ),

                // Pixel loupe & HEX picker (before selection).
                if (patch != null && crop == null && !isImageMode)
                  Positioned(
                    left: (cursor.dx + 22).clamp(
                      8,
                      math.max(8, viewport.width - 136),
                    ),
                    top: (cursor.dy + 22).clamp(
                      8,
                      math.max(8, viewport.height - 178),
                    ),
                    child: IgnorePointer(
                      child: _pill(
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CustomPaint(
                              size: const Size(99, 99),
                              painter: _PixelPainter(patch!),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              copiedHex != null
                                  ? s.copiedHexLabel(copiedHex!)
                                  : s.hexCopyHint(patch!.centerHex),
                              style: TextStyle(
                                color: copiedHex != null
                                    ? ToolStyle.accent
                                    : Colors.white,
                                fontSize: 10,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Inline error banner (no toast/snackbar).
                if (error != null)
                  Positioned(
                    top: 14,
                    left: 24,
                    right: 24,
                    child: Center(
                      child: _pill(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                error!,
                                style: const TextStyle(
                                  color: ToolStyle.error,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => setState(() => error = null),
                              child: const Icon(
                                Icons.close,
                                size: 15,
                                color: ToolStyle.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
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
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, size: 18),
    color: selected ? ToolStyle.accent : Colors.white,
    disabledColor: Colors.white24,
    style: selected
        ? IconButton.styleFrom(backgroundColor: Colors.white12)
        : null,
  );

  Widget _pill(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: ToolStyle.surface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: ToolStyle.border),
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
    this.isImageMode = false,
    this.selectedIndex,
    this.hiddenIndex,
    this.draggingIndex,
    this.draggingPreview,
  });
  final bool preview;
  final bool isImageMode;
  final Rect? selection;
  final List<Annotation> items;
  final Annotation? draft;
  final int? selectedIndex;
  final int? hiddenIndex;
  final int? draggingIndex;
  final Annotation? draggingPreview;

  void _paintPrivacyBox(Canvas canvas, Annotation item) {
    final rect = Rect.fromPoints(item.points.first, item.points.last);
    canvas.drawRect(
      rect,
      Paint()
        ..color =
            (item.tool == AnnotationTool.blur ? ToolStyle.accent : Colors.white)
                .withValues(alpha: 0.22),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = ToolStyle.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _paintSelectionOutline(Canvas canvas, Rect rect) {
    final box = rect.inflate(5);
    canvas.drawRect(
      box,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawRect(
      box,
      Paint()
        ..color = ToolStyle.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    final fill = Paint()..color = Colors.white;
    final stroke = Paint()
      ..color = ToolStyle.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final corner in [
      box.topLeft,
      box.topRight,
      box.bottomLeft,
      box.bottomRight,
    ]) {
      final dot = Rect.fromCenter(center: corner, width: 6, height: 6);
      canvas.drawRect(dot, fill);
      canvas.drawRect(dot, stroke);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()..addRect(Offset.zero & size);
    if (selection case final crop?) {
      shade.addRect(crop);
      shade.fillType = PathFillType.evenOdd;
    }
    if (!isImageMode || selection != (Offset.zero & size)) {
      canvas.drawPath(
        shade,
        Paint()..color = Colors.black.withValues(alpha: .42),
      );
    }
    if (selection case final crop?) {
      canvas.save();
      canvas.clipRect(crop);
      Annotation? selectedItem;
      for (var i = 0; i < items.length; i++) {
        if (i == hiddenIndex) continue;
        final item = (i == draggingIndex && draggingPreview != null)
            ? draggingPreview!
            : items[i];
        if (i == draggingIndex &&
            (item.tool == AnnotationTool.mosaic ||
                item.tool == AnnotationTool.blur)) {
          _paintPrivacyBox(canvas, item);
        } else {
          item.paint(canvas);
        }
        if (i == selectedIndex) selectedItem = item;
      }
      if (draft case final d?) {
        if (d.tool == AnnotationTool.mosaic || d.tool == AnnotationTool.blur) {
          _paintPrivacyBox(canvas, d);
        } else {
          d.paint(canvas);
        }
      }
      if (selectedItem != null && selectedIndex != hiddenIndex) {
        _paintSelectionOutline(canvas, selectedItem.bounds());
      }
      canvas.restore();
      canvas.drawRect(
        crop,
        Paint()
          ..color = ToolStyle.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = preview ? 2 : 1.5,
      );
      if (!preview) {
        final handles = [
          crop.topLeft,
          crop.topCenter,
          crop.topRight,
          crop.centerRight,
          crop.bottomRight,
          crop.bottomCenter,
          crop.bottomLeft,
          crop.centerLeft,
        ];
        final fill = Paint()..color = Colors.white;
        final stroke = Paint()
          ..color = ToolStyle.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        for (final p in handles) {
          final r = RRect.fromRectAndRadius(
            Rect.fromCenter(center: p, width: 7, height: 7),
            const Radius.circular(2),
          );
          canvas.drawRRect(r, fill);
          canvas.drawRRect(r, stroke);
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
