import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

enum AnnotationTool { rectangle, arrow, pen, text, mosaic, blur, move }

class Annotation {
  Annotation({
    required this.tool,
    required List<Offset> points,
    this.color = const Color(0xFFFF665C),
    this.width = 3,
    this.text = '',
  }) : points = List.unmodifiable(points);
  final AnnotationTool tool;
  final List<Offset> points;
  final Color color;
  final double width;
  final String text;

  Annotation copyWith({
    List<Offset>? points,
    Color? color,
    double? width,
    String? text,
  }) => Annotation(
    tool: tool,
    points: points ?? this.points,
    color: color ?? this.color,
    width: width ?? this.width,
    text: text ?? this.text,
  );

  Annotation translated(Offset delta) =>
      copyWith(points: [for (final p in points) p + delta]);

  TextPainter _buildTextPainter() => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: width * 6,
        fontWeight: FontWeight.w600,
        height: 1.25,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 1000);

  Rect bounds() {
    if (points.isEmpty) return Rect.zero;
    if (tool == AnnotationTool.text) {
      final painter = _buildTextPainter();
      final size = painter.size;
      painter.dispose();
      return Rect.fromLTWH(
        points.first.dx,
        points.first.dy,
        math.max(16, size.width),
        math.max(width * 6 * 1.25, size.height),
      );
    }
    if (points.length == 1) {
      return Rect.fromCenter(center: points.first, width: 2, height: 2);
    }
    if (tool == AnnotationTool.pen) {
      double minX = points.first.dx, maxX = points.first.dx;
      double minY = points.first.dy, maxY = points.first.dy;
      for (final p in points.skip(1)) {
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
      return Rect.fromLTRB(minX, minY, maxX, maxY);
    }
    return Rect.fromPoints(points.first, points.last);
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq < 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx) + ((p.dy - a.dy) * ab.dy)) / lenSq;
    final clamped = t.clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * clamped, a.dy + ab.dy * clamped);
    return (p - proj).distance;
  }

  bool hitTest(Offset point, {double tolerance = 9}) {
    if (points.isEmpty) return false;
    final tol = math.max(tolerance, width + 4);
    switch (tool) {
      case AnnotationTool.text:
      case AnnotationTool.mosaic:
      case AnnotationTool.blur:
        return bounds().inflate(6).contains(point);
      case AnnotationTool.rectangle:
        final rect = bounds();
        if (rect.width <= tol * 2 || rect.height <= tol * 2) {
          return rect.inflate(tol).contains(point);
        }
        return rect.inflate(tol).contains(point) &&
            !rect.deflate(tol).contains(point);
      case AnnotationTool.arrow:
        if (points.length < 2) return false;
        final a = points.first, b = points.last;
        if (_distanceToSegment(point, a, b) <= tol) return true;
        final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
        final head = math.min(16.0, (b - a).distance * .4);
        for (final delta in [-.5, .5]) {
          final wing =
              b -
              Offset(math.cos(angle + delta), math.sin(angle + delta)) * head;
          if (_distanceToSegment(point, b, wing) <= tol) return true;
        }
        return false;
      case AnnotationTool.pen:
        if (points.length < 2) return false;
        if (!bounds().inflate(tol).contains(point)) return false;
        for (var i = 0; i < points.length - 1; i++) {
          if (_distanceToSegment(point, points[i], points[i + 1]) <= tol) {
            return true;
          }
        }
        return false;
      case AnnotationTool.move:
        return false;
    }
  }

  void paint(Canvas canvas) {
    if (tool == AnnotationTool.text && points.isNotEmpty) {
      final painter = _buildTextPainter();
      painter.paint(canvas, points.first);
      painter.dispose();
      return;
    }
    if (points.length < 2) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final a = points.first;
    final b = points.last;
    switch (tool) {
      case AnnotationTool.rectangle:
        canvas.drawRect(Rect.fromPoints(a, b), paint);
      case AnnotationTool.arrow:
        canvas.drawLine(a, b, paint);
        final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
        final head = math.min(16.0, (b - a).distance * .4);
        for (final delta in [-.5, .5]) {
          canvas.drawLine(
            b,
            b - Offset(math.cos(angle + delta), math.sin(angle + delta)) * head,
            paint,
          );
        }
      case AnnotationTool.text:
      case AnnotationTool.mosaic:
      case AnnotationTool.blur:
      case AnnotationTool.move:
        break;
      case AnnotationTool.pen:
        final path = Path()..moveTo(a.dx, a.dy);
        for (final p in points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, paint);
    }
  }
}

class AnnotationHistory extends ChangeNotifier {
  List<Annotation> _items = [];
  final List<List<Annotation>> _undoStack = [];
  final List<List<Annotation>> _redoStack = [];

  List<Annotation> get items => List.unmodifiable(_items);
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void _commit(List<Annotation> next) {
    _undoStack.add(_items);
    _items = List.unmodifiable(next);
    _redoStack.clear();
    notifyListeners();
  }

  void add(Annotation item) => _commit([..._items, item]);

  void replaceAt(int index, Annotation item) {
    if (index < 0 || index >= _items.length) return;
    final next = List<Annotation>.of(_items);
    next[index] = item;
    _commit(next);
  }

  void removeAt(int index) {
    if (index < 0 || index >= _items.length) return;
    final next = List<Annotation>.of(_items)..removeAt(index);
    _commit(next);
  }

  void undo() {
    if (!canUndo) return;
    _redoStack.add(_items);
    _items = _undoStack.removeLast();
    notifyListeners();
  }

  void redo() {
    if (!canRedo) return;
    _undoStack.add(_items);
    _items = _redoStack.removeLast();
    notifyListeners();
  }

  void clear() {
    _items = [];
    _undoStack.clear();
    _redoStack.clear();
    notifyListeners();
  }
}

/// Rasterizes only vectors. Native code crops the original texture and composites
/// this transparent layer at exactly the same physical-pixel dimensions.
Future<Uint8List> renderOverlay(
  List<Annotation> items,
  Rect crop,
  double scale,
) async {
  if (crop.isEmpty || !scale.isFinite || scale <= 0) {
    throw ArgumentError('A non-empty crop and positive scale are required.');
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(scale)
    ..translate(-crop.left, -crop.top);
  canvas.clipRect(crop);
  for (final item in items) {
    item.paint(canvas);
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (crop.width * scale).round(),
    (crop.height * scale).round(),
  );
  try {
    return (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

/// Snaps both edges to the pixel grid; used for native crop and overlay together.
Rect pixelAlignedCrop(Rect rect, Size bounds, double scale) {
  final clipped = rect.intersect(Offset.zero & bounds);
  if (clipped.isEmpty) return Rect.zero;
  double snap(double v) => (v * scale).round() / scale;
  return Rect.fromLTRB(
    snap(clipped.left),
    snap(clipped.top),
    snap(clipped.right),
    snap(clipped.bottom),
  );
}
