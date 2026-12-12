import 'package:flutter/painting.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

Rect regionRect(CaptureRegion region) =>
    Rect.fromLTWH(region.x, region.y, region.width, region.height);

String regionLabel(CaptureRegion region) => switch (region.kind) {
  'window' => '窗口',
  'rectangle' => '区块',
  'text' => '文字段落',
  _ => '整个屏幕',
};

/// Prefer the smallest visible block, then its frontmost window, then the screen.
/// A background window must never win merely because it is smaller.
List<CaptureRegion> regionsAt(
  List<CaptureRegion> regions,
  Offset point,
  Size size,
) {
  final bounds = Offset.zero & size;
  if (!bounds.contains(point)) return [];
  final valid = regions.where((r) {
    final rect = regionRect(r);
    return rect.isFinite && rect.width >= 2 && rect.height >= 2;
  }).toList();
  final windows = valid.where(
    (r) => r.kind == 'window' && regionRect(r).contains(point),
  );
  final front = windows.firstOrNull;
  final frontRect = front == null ? null : regionRect(front).intersect(bounds);
  final blocks =
      valid.where((r) {
        if (r.kind == 'window') return false;
        final rect = regionRect(r).intersect(bounds);
        return rect.contains(point) &&
            (frontRect == null ||
                frontRect.inflate(2).contains(rect.topLeft) &&
                    frontRect.inflate(2).contains(rect.bottomRight));
      }).toList()..sort((a, b) {
        final area = (a.width * a.height).compareTo(b.width * b.height);
        return area != 0 ? area : a.kind.compareTo(b.kind);
      });
  final candidates = [...blocks, ?front];
  final result = <CaptureRegion>[];
  for (final r in candidates) {
    final rect = regionRect(r).intersect(bounds);
    if (result.any((other) {
      final previous = regionRect(other);
      return (previous.topLeft - rect.topLeft).distance < 3 &&
          (previous.bottomRight - rect.bottomRight).distance < 3;
    })) {
      continue;
    }
    result.add(
      CaptureRegion(
        x: rect.left,
        y: rect.top,
        width: rect.width,
        height: rect.height,
        kind: r.kind,
      ),
    );
  }
  if (!result.any((r) => regionRect(r) == bounds)) {
    result.add(
      CaptureRegion(
        x: 0,
        y: 0,
        width: size.width,
        height: size.height,
        kind: 'display',
      ),
    );
  }
  return result;
}
