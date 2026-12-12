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
      'openScreenCaptureSettings',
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
    reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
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
  testWidgets('denied permission never captures or prompts on repeated hotkeys', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0, prompts = 0;
    reply('startCaptureSession', (_) {
      attempts++;
      return ['unexpected', 'Must not capture', null];
    });
    reply('openScreenCaptureSettings', (_) {
      prompts++;
      return <Object?>[];
    });
    await tester.pumpWidget(const KachaApp());
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      // Exercise the same generated reverse channel used by the Carbon hotkey.
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.flutter.pigeon.native_capture_kit.CaptureFlutterApi.onGlobalHotkeyTriggered',
        CaptureFlutterApi.pigeonChannelCodec.encodeMessage(null),
        (_) {},
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('开始截图'));
    await tester.pumpAndSettle();
    expect(attempts, 0);
    expect(prompts, 0);
    expect(find.textContaining('尚未获得屏幕录制权限'), findsOneWidget);
    expect(find.byType(Texture), findsNothing);
    await tester.tap(find.text('开启屏幕录制权限'));
    await tester.pumpAndSettle();
    expect(prompts, 1);
    expect(attempts, 0);
    // A new grant is read on the next capture; a denial is not cached forever.
    reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
    await tester.tap(find.text('开始截图'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(prompts, 1);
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
