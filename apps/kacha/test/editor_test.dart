import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/capture_editor.dart';
import 'package:kacha/l10n.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'save cancellation keeps selection; copy exports aligned native crop',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <ExportRequest>[];
      final locked = <bool>[];
      var completed = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      void mock(String name, Object? Function(Object?) handler) {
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

      mock('setSelectionLocked', (args) {
        locked.add((args as List).first as bool);
        return <Object?>[];
      });
      mock('exportAnnotatedImage', (args) {
        final request = (args as List).first as ExportRequest;
        requests.add(request);
        return [request.saveToFile ? null : '/tmp/kacha-test.png'];
      });
      final display = DisplaySnapshot(
        displayId: 'screen',
        textureId: 1,
        logicalX: -1000,
        logicalY: 0,
        logicalWidth: 1000,
        logicalHeight: 700,
        devicePixelRatio: 2,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: CaptureEditor(
            api: CaptureHostApi(),
            session: CaptureSession(
              sessionId: 'session',
              activeDisplayId: 'screen',
              displays: [display],
            ),
            display: display,
            initialAction: 'copy',
            caps: CaptureCapabilities(screenshot: true, ocr: true, pin: true),
            onCancel: () async {},
            onComplete: (_, _, _, _) async {
              completed = true;
            },
          ),
        ),
      );
      await tester.dragFrom(const Offset(100, 100), const Offset(300, 200));
      await tester.pumpAndSettle();
      expect(locked, [true]);
      await tester.tap(find.byTooltip(AppStrings.zh.actionSavePng));
      await tester.pumpAndSettle();
      expect(completed, false);
      expect(find.byTooltip(AppStrings.zh.actionSavePng), findsOneWidget);
      expect(requests.single.annotationOverlayPng, isNull);
      expect(requests.single.devicePixelRatio, 2);
      expect(requests.single.displayId, 'screen');
      // Global negative monitor origin must not be added to local crop coordinates.
      expect(
        requests.single.cropRectLogical.take(2).every((v) => v >= 0),
        true,
      );
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      expect(completed, true);
      expect(requests.last.copyToClipboard, true);
      expect(requests.last.cropRectLogical, requests.first.cropRectLogical);
      expect(tester.takeException(), isNull);
    },
  );
}
