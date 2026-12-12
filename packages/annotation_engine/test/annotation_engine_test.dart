import 'dart:ui' as ui;
import 'package:annotation_engine/annotation_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('new edits invalidate redo without mutating committed strokes', () {
    final history = AnnotationHistory();
    final points = [Offset.zero, const Offset(10, 10)];
    history.add(Annotation(tool: AnnotationTool.pen, points: points));
    points.add(const Offset(20, 20));
    expect(history.items.single.points.length, 2);
    history.undo();
    expect(history.canRedo, true);
    history.redo();
    expect(history.items.length, 1);
    history.undo();
    history.add(Annotation(tool: AnnotationTool.arrow, points: points));
    expect(history.canRedo, false);
    history.dispose();
  });
  test('mixed DPI crops are clamped and aligned on physical pixels', () {
    final crop = pixelAlignedCrop(
      const Rect.fromLTRB(-3, 7.1, 100.2, 300),
      const Size(200, 200),
      1.5,
    );
    expect(crop.left, 0);
    expect(crop.bottom, 200);
    expect(crop.top * 1.5, 11);
    expect(crop.right * 1.5, 150);
  });
  test(
    'transparent export preserves crop offset and retina dimensions',
    () async {
      final png = await renderOverlay(
        [
          Annotation(
            tool: AnnotationTool.rectangle,
            points: [const Offset(12, 22), const Offset(28, 38)],
          ),
        ],
        const Rect.fromLTWH(10, 20, 20, 20),
        2,
      );
      final codec = await ui.instantiateImageCodec(png);
      final image = (await codec.getNextFrame()).image;
      expect(image.width, 40);
      expect(image.height, 40);
      final bytes = (await image.toByteData())!.buffer.asUint8List();
      expect(bytes[(20 * 40 + 20) * 4 + 3], 0);
      expect(bytes.any((v) => v > 0), true);
      image.dispose();
      codec.dispose();
    },
  );
}
