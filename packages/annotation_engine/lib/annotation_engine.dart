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

  void paint(Canvas canvas) {
    if (tool == AnnotationTool.text && points.isNotEmpty) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: width * 6,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 1000);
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
  final List<Annotation> _items = [];
  final List<Annotation> _redo = [];
  List<Annotation> get items => List.unmodifiable(_items);
  bool get canUndo => _items.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  void add(Annotation item) {
    _items.add(item);
    _redo.clear();
    notifyListeners();
  }

  void undo() {
    if (canUndo) {
      _redo.add(_items.removeLast());
      notifyListeners();
    }
  }

  void redo() {
    if (canRedo) {
      _items.add(_redo.removeLast());
      notifyListeners();
    }
  }

  void clear() {
    _items.clear();
    _redo.clear();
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
