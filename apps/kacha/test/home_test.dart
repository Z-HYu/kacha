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
    reply('showCaptureToolbar', (_) => <Object?>[]);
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
      'endCaptureSession',
      'showCaptureToolbar',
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
    reply('startCaptureSession', (args) {
      expect(args, [false]);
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
      final response = await tester.binding.defaultBinaryMessenger
          .handlePlatformMessage(
            'dev.flutter.pigeon.native_capture_kit.CaptureFlutterApi.onGlobalHotkeyTriggered',
            CaptureFlutterApi.pigeonChannelCodec.encodeMessage(null),
            (_) {},
          );
      expect(
        CaptureFlutterApi.pigeonChannelCodec.decodeMessage(response),
        <Object?>[],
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

  testWidgets(
    'hotkey shows mode toolbar before capture; chosen mode opens background editor',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
      var starts = 0, ends = 0, toolbars = 0;
      reply('showCaptureToolbar', (_) {
        toolbars++;
        return <Object?>[];
      });
      reply('startCaptureSession', (args) {
        expect(args, [true]);
        starts++;
        return [
          CaptureSession(
            sessionId: 'background',
            activeDisplayId: 'display',
            displays: [
              DisplaySnapshot(
                displayId: 'display',
                textureId: 1,
                logicalX: 0,
                logicalY: 0,
                logicalWidth: 1080,
                logicalHeight: 740,
                devicePixelRatio: 2,
              ),
            ],
          ),
        ];
      });
      reply('endCaptureSession', (args) {
        expect(args, ['background']);
        ends++;
        return <Object?>[];
      });
      await tester.pumpWidget(const KachaApp());
      await tester.pumpAndSettle();
      Future<ByteData?>
      hotkey() => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.flutter.pigeon.native_capture_kit.CaptureFlutterApi.onGlobalHotkeyTriggered',
        CaptureFlutterApi.pigeonChannelCodec.encodeMessage(null),
        (_) {},
      );
      final response = await hotkey();
      expect(
        CaptureFlutterApi.pigeonChannelCodec.decodeMessage(response),
        <Object?>[],
      );
      await tester.pumpAndSettle();
      expect(starts, 0);
      expect(toolbars, 1);
      expect(find.byType(Texture), findsNothing);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.flutter.pigeon.native_capture_kit.CaptureFlutterApi.onCaptureModeSelected',
        CaptureFlutterApi.pigeonChannelCodec.encodeMessage(['scroll']),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(starts, 1);
      expect(find.byType(Texture), findsOneWidget);
      expect(find.text('工作台'), findsNothing);
      await hotkey();
      await tester.pumpAndSettle();
      expect(starts, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(ends, 1);
      expect(find.byType(Texture), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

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
