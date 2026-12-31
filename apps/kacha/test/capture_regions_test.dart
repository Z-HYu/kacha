import 'dart:async';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/capture_editor.dart';
import 'package:kacha/capture_regions.dart';
import 'package:kacha/l10n.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

CaptureRegion region(double x, double y, double w, double h, String kind) =>
    CaptureRegion(x: x, y: y, width: w, height: h, kind: kind);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final window = region(50, 80, 700, 500, 'window');
  final card = region(200, 160, 300, 200, 'rectangle');
  final text = region(240, 190, 180, 80, 'text');
  test(
    'nested blocks precede frontmost window, hidden windows are excluded',
    () {
      final result = regionsAt(
        [
          window,
          region(250, 200, 100, 100, 'window'),
          card,
          text,
          region(0, 0, 1000, 700, 'rectangle'),
        ],
        const Offset(300, 220),
        const Size(1000, 700),
      );
      expect(result.map((r) => r.kind), [
        'text',
        'rectangle',
        'window',
        'display',
      ]);
      expect(regionRect(result[2]), const Rect.fromLTWH(50, 80, 700, 500));
    },
  );
  test('clip to display, deduplicate, and ignore invalid rectangles', () {
    final result = regionsAt(
      [
        region(-50, -20, 200, 120, 'window'),
        region(0, 0, 150, 100, 'rectangle'),
        region(double.nan, 0, 30, 30, 'text'),
      ],
      const Offset(10, 10),
      const Size(1000, 700),
    );
    expect(result.length, 2);
    expect(regionRect(result.first), const Rect.fromLTWH(0, 0, 150, 100));
    expect(regionsAt([], const Offset(-1, 0), const Size(1000, 700)), isEmpty);
  });

  Future<void> editor(
    WidgetTester tester, {
    required FutureOr<List<CaptureRegion>> Function() detect,
    required List<ExportRequest> exports,
  }) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    void mock(String name, FutureOr<Object?> Function(Object?) callback) {
      final channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.native_capture_kit.CaptureHostApi.$name',
        CaptureHostApi.pigeonChannelCodec,
      );
      messenger.setMockDecodedMessageHandler<Object?>(
        channel,
        (args) async => callback(args),
      );
      addTearDown(() => messenger.setMockMessageHandler(channel.name, null));
    }

    mock('detectCaptureRegions', (_) async => [await detect()]);
    mock('setSelectionLocked', (_) => <Object?>[]);
    mock(
      'samplePixelPatch',
      (_) => ['unavailable', 'no sample in this test', null],
    );
    mock('exportAnnotatedImage', (args) {
      exports.add((args as List).first as ExportRequest);
      return [
        null,
      ]; // Keep the editor for assertions, as with a cancelled save.
    });
    final display = DisplaySnapshot(
      displayId: 'left',
      textureId: 1,
      logicalX: -1000,
      logicalY: -700,
      logicalWidth: 1000,
      logicalHeight: 700,
      devicePixelRatio: 2,
      regions: [window],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CaptureEditor(
          api: CaptureHostApi(),
          session: CaptureSession(
            sessionId: 'test',
            activeDisplayId: 'left',
            displays: [display],
          ),
          display: display,
          initialAction: 'copy',
          caps: CaptureCapabilities(
            screenshot: true,
            ocr: true,
            pin: true,
            liveCapture: true,
          ),
          onCancel: () async {},
          onComplete: (_, _, _, _) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(300, 220));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'before selection only mode options appear; editing tools appear after selection',
    (tester) async {
      final exports = <ExportRequest>[];
      await editor(
        tester,
        detect: () => [window, card, text],
        exports: exports,
      );
      expect(find.text('区域截图'), findsOneWidget);
      expect(find.text('长截图'), findsOneWidget);
      expect(find.text('录屏'), findsOneWidget);
      expect(find.text('GIF'), findsOneWidget);
      // Editing tools must remain hidden before selection.
      expect(find.byTooltip('方框'), findsNothing);
      expect(find.byTooltip('画笔'), findsNothing);
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsNothing);
      await tester.tap(find.text('长截图'));
      await tester.pumpAndSettle();
      expect(exports, isEmpty);
      await tester.tap(find.text('GIF'));
      await tester.pumpAndSettle();
      await hover(tester);
      await tester.tapAt(const Offset(300, 220));
      await tester.pumpAndSettle();
      expect(find.text('360 × 160 px'), findsOneWidget);
      expect(find.text('开始录制'), findsOneWidget);
      // Switch back to screenshot mode: editing tools appear now.
      await tester.tap(find.byTooltip('区域截图'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('方框'), findsOneWidget);
      expect(find.byTooltip('画笔'), findsOneWidget);
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsOneWidget);
      expect(exports, isEmpty);
    },
  );

  testWidgets(
    'hover then click selects a text block; export uses local Retina geometry',
    (tester) async {
      final exports = <ExportRequest>[];
      await editor(
        tester,
        detect: () => [window, card, text],
        exports: exports,
      );
      await hover(tester);
      expect(find.textContaining('点击确认'), findsNothing);
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsNothing);
      await tester.tapAt(const Offset(300, 220));
      await tester.pumpAndSettle();
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(exports.single.cropRectLogical, [240, 190, 180, 80]);
      expect(exports.single.devicePixelRatio, 2);
      expect(exports.single.annotationOverlayPng, isNull);
    },
  );
  testWidgets('Tab cycles nested regions and Enter confirms before exporting', (
    tester,
  ) async {
    final exports = <ExportRequest>[];
    await editor(tester, detect: () => [window, card, text], exports: exports);
    await hover(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(exports, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(exports.single.cropRectLogical, [200, 160, 300, 200]);
  });
  testWidgets('late recognition cannot replace a manual drag selection', (
    tester,
  ) async {
    final pending = Completer<List<CaptureRegion>>();
    final exports = <ExportRequest>[];
    await editor(tester, detect: () => pending.future, exports: exports);
    await hover(tester);
    await tester.dragFrom(const Offset(100, 100), const Offset(300, 200));
    await tester.pumpAndSettle();
    pending.complete([window, card, text]);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(exports.single.cropRectLogical, [100, 100, 300, 200]);
    await tester.tap(find.byTooltip('重新框选'));
    await tester.pumpAndSettle();
    expect(find.byTooltip(AppStrings.zh.actionSavePng), findsNothing);
    expect(find.text('区域截图'), findsOneWidget);
  });
  testWidgets(
    'recognition failure keeps window and manual selection available',
    (tester) async {
      final exports = <ExportRequest>[];
      await editor(
        tester,
        detect: () => throw StateError('Vision unavailable'),
        exports: exports,
      );
      await hover(tester);
      await tester.tapAt(const Offset(300, 220));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(exports.single.cropRectLogical, [50, 80, 700, 500]);
      expect(tester.takeException(), isNull);
    },
  );
}
