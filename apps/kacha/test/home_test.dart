import 'dart:convert';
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
      'showPermissionDragHelper',
      'endCaptureSession',
      'editImage',
      'getPreferences',
      'updatePreferences',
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
    await tester.pumpWidget(const KachaApp(initialLocale: Locale('zh')));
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
  testWidgets('failed hotkey returns from settings with a visible retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    reply(
      'capabilities',
      (_) => [
        CaptureCapabilities(
          screenshot: true,
          ocr: true,
          pin: true,
          settings: true,
        ),
      ],
    );
    reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
    reply('getPreferences', (_) => ['{}']);
    final attempts = <bool>[];
    reply('startCaptureSession', (args) {
      attempts.add((args as List).first as bool);
      return ['native-error', '兼容模式截图失败', null];
    });
    await tester.pumpWidget(const KachaApp(initialLocale: Locale('zh')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('界面语言'), findsOneWidget);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'dev.flutter.pigeon.native_capture_kit.CaptureFlutterApi.onGlobalHotkeyTriggered',
      CaptureFlutterApi.pigeonChannelCodec.encodeMessage(null),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('兼容模式截图失败'), findsOneWidget);
    await tester.tap(find.text('开始截图'));
    await tester.pumpAndSettle();
    expect(attempts, [true, false]);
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
    reply('showPermissionDragHelper', (_) => <Object?>[]);
    await tester.pumpWidget(const KachaApp(initialLocale: Locale('zh')));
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
    'authorized hotkey directly opens background capture and Escape ends it',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
      var starts = 0, ends = 0;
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
      await tester.pumpWidget(const KachaApp(initialLocale: Locale('zh')));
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
    await tester.pumpWidget(const KachaApp(initialLocale: Locale('zh')));
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.ancestor(of: find.text('开始截图'), matching: find.byType(FilledButton)),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'scroll capture completion opens editor directly for annotation and copy',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
      String? editedPath;
      reply('editImage', (args) {
        editedPath = (args as List).first as String;
        return [
          CaptureSession(
            sessionId: 'scroll-edit',
            activeDisplayId: 'image',
            displays: [
              DisplaySnapshot(
                displayId: 'image',
                textureId: 7,
                logicalX: 0,
                logicalY: 0,
                logicalWidth: 640,
                logicalHeight: 1800,
                devicePixelRatio: 2,
              ),
            ],
          ),
        ];
      });
      await tester.pumpWidget(const KachaApp(initialLocale: Locale('zh')));
      await tester.pumpAndSettle();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.flutter.pigeon.native_capture_kit.CaptureFlutterApi.onLiveCaptureCompleted',
        CaptureFlutterApi.pigeonChannelCodec.encodeMessage([
          '/tmp/scroll-result.png',
          'scroll',
        ]),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(editedPath, '/tmp/scroll-result.png');
      expect(find.byTooltip('画笔'), findsOneWidget);
      expect(find.byTooltip('文字标注'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('i18n supports English locale and switches live in Settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    reply(
      'capabilities',
      (_) => [
        CaptureCapabilities(
          screenshot: true,
          ocr: true,
          pin: true,
          settings: true,
        ),
      ],
    );
    reply('checkScreenCapturePermission', (_) => [CapturePermission.granted]);
    var prefs = <String, dynamic>{
      'shortcut': 'cmdShiftA',
      'actualShortcut': '⌘ ⇧ A',
      'autoSave': false,
      'autoSavePath': '',
      'launchAtLogin': false,
      'loginApprovalRequired': false,
      'aiEndpoint': '',
      'aiModel': '',
      'aiKeyConfigured': false,
      'language': 'system',
    };
    reply('getPreferences', (_) => [jsonEncode(prefs)]);
    reply('updatePreferences', (args) {
      prefs =
          jsonDecode((args as List).first as String) as Map<String, dynamic>;
      return [jsonEncode(prefs)];
    });

    await tester.pumpWidget(const KachaApp(initialLocale: Locale('en')));
    await tester.pumpAndSettle();
    expect(find.text('Great ideas, in a snap.'), findsOneWidget);
    expect(find.text('Start Capture'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    expect(prefs['language'], 'zh');
    expect(find.text('界面语言'), findsOneWidget);

    await tester.tap(find.text('工作台'));
    await tester.pumpAndSettle();
    expect(find.text('好想法，咔嚓一下。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
