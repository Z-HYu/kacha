import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/capture_editor.dart';
import 'package:kacha/l10n.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  void reply(String name, Object? Function(Object?) handler) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel = BasicMessageChannel<Object?>(
      'dev.flutter.pigeon.native_capture_kit.CaptureHostApi.$name',
      CaptureHostApi.pigeonChannelCodec,
    );
    messenger.setMockDecodedMessageHandler<Object?>(
      channel,
      (args) async => handler(args),
    );
    addTearDown(() => messenger.setMockMessageHandler(channel.name, null));
  }

  Future<void> editor(
    WidgetTester tester, {
    String action = 'copy',
    Future<void> Function()? onCancel,
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    reply('setSelectionLocked', (_) => <Object?>[]);
    reply('detectCaptureRegions', (_) => [<CaptureRegion>[]]);
    final display = DisplaySnapshot(
      displayId: 'screen',
      textureId: 1,
      logicalX: 0,
      logicalY: 0,
      logicalWidth: 1400,
      logicalHeight: 900,
      devicePixelRatio: 2,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CaptureEditor(
          api: CaptureHostApi(),
          session: CaptureSession(
            sessionId: 'test',
            activeDisplayId: 'screen',
            displays: [display],
          ),
          display: display,
          initialAction: action,
          caps: CaptureCapabilities(
            screenshot: true,
            ocr: true,
            pin: true,
            liveCapture: true,
          ),
          onCancel: onCancel ?? () async {},
          onComplete: (_, _, _, _) async {},
        ),
      ),
    );
    await tester.dragFrom(const Offset(100, 100), const Offset(400, 300));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'privacy mask remains native, undo restores original preview and export',
    (tester) async {
      final exports = <ExportRequest>[];
      reply('renderRedactedPreview', (_) => [99]);
      reply('exportAnnotatedImage', (args) {
        exports.add((args as List).first as ExportRequest);
        return [null];
      });
      await editor(tester);
      await tester.tap(find.byTooltip('马赛克'));
      await tester.dragFrom(const Offset(150, 150), const Offset(80, 50));
      await tester.pumpAndSettle();
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 99);
      await tester.tap(find.byTooltip(AppStrings.zh.actionSavePng));
      await tester.pumpAndSettle();
      expect(exports.single.redactions!.single.kind, 'mosaic');
      expect(exports.single.redactions!.single.x, 150);
      expect(exports.single.redactions!.single.width, 80);
      await tester.tap(find.byTooltip(AppStrings.zh.undo));
      await tester.pumpAndSettle();
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 1);
      await tester.tap(find.byTooltip(AppStrings.zh.actionSavePng));
      await tester.pumpAndSettle();
      expect(exports.last.redactions, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'moving and resizing selection exports exact Retina coordinates',
    (tester) async {
      ExportRequest? exported;
      reply('exportAnnotatedImage', (args) {
        exported = (args as List).first as ExportRequest;
        return [null];
      });
      await editor(tester);
      await tester.tap(find.byTooltip('移动选区'));
      await tester.dragFrom(const Offset(250, 200), const Offset(30, 40));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(530, 440), const Offset(50, 20));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(AppStrings.zh.actionSavePng));
      await tester.pumpAndSettle();
      expect(exported!.cropRectLogical, [130, 140, 450, 320]);
      expect(exported!.devicePixelRatio, 2);
    },
  );
  testWidgets(
    'scroll capture passes selected local region without audio and handles failure',
    (tester) async {
      LiveCaptureConfig? config;
      reply('startLiveCapture', (args) {
        config = (args as List).first as LiveCaptureConfig;
        return ['stream-failed', '显示器已断开', null];
      });
      await editor(tester);
      await tester.tap(find.byTooltip('长截图'));
      await tester.pumpAndSettle();
      // Switching mode after selection keeps the region for confirmation.
      expect(config, isNull);
      await tester.tap(find.text('开始自动长截图'));
      await tester.pumpAndSettle();
      expect(config!.rect, [100, 100, 400, 300]);
      expect(config!.mode, 'scroll');
      expect(config!.systemAudio, false);
      expect(config!.microphone, false);
      expect(find.textContaining('显示器已断开'), findsOneWidget);
      expect(find.byTooltip('长截图'), findsOneWidget);
    },
  );
  testWidgets(
    'automatic scroll selection is focused and requests access only on confirmation',
    (tester) async {
      var requests = 0;
      var dragHelpers = 0;
      var cancelled = false;
      reply(
        'startLiveCapture',
        (_) => ['auto-scroll-permission', '自动滚动需要辅助功能权限。', null],
      );
      reply('requestAutoScrollAccess', (_) {
        expect(cancelled, isTrue);
        requests++;
        return [false];
      });
      reply('showPermissionDragHelper', (args) {
        expect(args, ['accessibility']);
        dragHelpers++;
        return <Object?>[];
      });
      await editor(
        tester,
        action: 'scroll',
        onCancel: () async {
          cancelled = true;
        },
      );
      expect(find.byTooltip('文字标注'), findsNothing);
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsNothing);
      await tester.tap(find.text('开始自动长截图'));
      await tester.pumpAndSettle();
      expect(find.text('允许自动滚动'), findsOneWidget);
      expect(requests, 0);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(cancelled, isFalse);
      await tester.tap(find.text('开始自动长截图'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('前往授权'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(dragHelpers, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'inline text annotation inserts an on-canvas field and Enter does not export',
    (tester) async {
      var exports = 0;
      reply('exportAnnotatedImage', (_) {
        exports++;
        return [null];
      });
      await editor(tester);
      await tester.tap(find.byTooltip('文字标注'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(180, 180));
      await tester.pumpAndSettle();
      // Inline TextField appears directly on canvas (no AlertDialog).
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField), '测试标注');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(exports, 0);
      // Clicking outside commits the inline text into annotation history.
      await tester.tapAt(const Offset(350, 350));
      await tester.pumpAndSettle();
      expect(find.byTooltip(AppStrings.zh.undo), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'image edit mode auto-selects full image and exposes annotation tools immediately',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final display = DisplaySnapshot(
        displayId: 'image',
        textureId: 2,
        logicalX: 0,
        logicalY: 0,
        logicalWidth: 600,
        logicalHeight: 1600,
        devicePixelRatio: 2,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CaptureEditor(
            api: CaptureHostApi(),
            session: CaptureSession(
              sessionId: 'img-edit',
              activeDisplayId: 'image',
              displays: [display],
            ),
            display: display,
            initialAction: 'copy',
            caps: CaptureCapabilities(
              screenshot: true,
              ocr: true,
              pin: true,
              liveCapture: true,
              settings: true,
            ),
            onCancel: () async {},
            onComplete: (_, _, _, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('画笔'), findsOneWidget);
      expect(find.byTooltip('文字标注'), findsOneWidget);
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'committed annotations can be selected, moved, re-edited inline, and deleted with Delete',
    (tester) async {
      await editor(tester);
      // Draw a rectangle inside selection (100,100)-(500,400).
      await tester.tap(find.byTooltip('方框'));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(160, 160), const Offset(100, 80));
      await tester.pumpAndSettle();

      // Switch to move/select mode by tapping 移动选区.
      await tester.tap(find.byTooltip('移动选区'));
      await tester.pumpAndSettle();

      // Tap rectangle top edge to select it -> delete button appears.
      await tester.tapAt(const Offset(210, 160));
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除选中 Delete'), findsOneWidget);

      // Drag the selected rectangle by (+40, +30).
      await tester.dragFrom(const Offset(210, 160), const Offset(40, 30));
      await tester.pumpAndSettle();

      // Press Delete to remove only the selected annotation.
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除选中 Delete'), findsNothing);

      // Add a text annotation, then tap it again to re-edit inline.
      await tester.tap(find.byTooltip('文字标注'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 220));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '旧文字');
      await tester.tapAt(const Offset(420, 340));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      // Tap on existing text opens inline editor populated with old text.
      await tester.tapAt(const Offset(215, 230));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '旧文字',
      );
      await tester.enterText(find.byType(TextField), '新文字');
      // Drag active inline text box via its drag handle before committing.
      await tester.drag(
        find.byIcon(Icons.drag_indicator),
        const Offset(30, 20),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(420, 340));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      // Even while staying in text tool, dragging an existing text moves it directly.
      await tester.dragFrom(const Offset(245, 250), const Offset(35, 25));
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除选中 Delete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
