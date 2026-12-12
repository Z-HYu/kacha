import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/main.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  void reply(String method, Object? Function(Object?) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          BasicMessageChannel<Object?>(
            'dev.flutter.pigeon.native_capture_kit.CaptureHostApi.$method',
            CaptureHostApi.pigeonChannelCodec,
          ),
          (message) async => handler(message),
        );
  }

  setUp(() {
    reply(
      'capabilities',
      (_) => [CaptureCapabilities(screenshot: true, ocr: true, pin: true)],
    );
    reply(
      'checkScreenCapturePermission',
      (_) => [CapturePermission.notDetermined],
    );
  });
  tearDown(() {
    for (final method in [
      'capabilities',
      'checkScreenCapturePermission',
      'startCaptureSession',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler(
            'dev.flutter.pigeon.native_capture_kit.CaptureHostApi.$method',
            null,
          );
    }
  });
  testWidgets('permission refusal returns to usable home and permits retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;
    reply('startCaptureSession', (_) {
      attempts++;
      return ['capture-denied', '屏幕录制授权被取消', null];
    });
    await tester.pumpWidget(const KachaApp());
    await tester.pumpAndSettle();
    expect(find.text('好想法，咔嚓一下。'), findsOneWidget);
    await tester.tap(find.text('开始截图'));
    await tester.pumpAndSettle();
    expect(find.text('屏幕录制授权被取消'), findsOneWidget);
    expect(find.byType(Texture), findsNothing);
    await tester.tap(find.text('开始截图'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });
  testWidgets('unavailable backend disables capture entry points', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    reply(
      'capabilities',
      (_) => [CaptureCapabilities(screenshot: false, ocr: false, pin: false)],
    );
    await tester.pumpWidget(const KachaApp());
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.ancestor(of: find.text('开始截图'), matching: find.byType(FilledButton)),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
