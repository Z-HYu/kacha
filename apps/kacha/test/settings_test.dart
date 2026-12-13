import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/settings_page.dart';
import 'package:native_capture_kit/native_capture_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'buildShortcutSpec validates modifiers and formats cross-platform labels',
    () {
      expect(
        buildShortcutSpec(
          key: LogicalKeyboardKey.digit4,
          meta: true,
          control: false,
          alt: false,
          shift: true,
        ),
        'shift+cmd+4',
      );
      expect(
        buildShortcutSpec(
          key: LogicalKeyboardKey.f2,
          meta: false,
          control: false,
          alt: false,
          shift: false,
        ),
        'F2',
      );
      // Reject bare letter or shift-only letter so normal typing is never broken.
      expect(
        buildShortcutSpec(
          key: LogicalKeyboardKey.keyA,
          meta: false,
          control: false,
          alt: false,
          shift: true,
        ),
        isNull,
      );
      expect(formatShortcutSpec('shift+cmd+4', isMacOS: true), '⇧ ⌘ 4');
      expect(
        formatShortcutSpec('ctrl+alt+S', isMacOS: false),
        'Ctrl + Alt + S',
      );
      expect(formatShortcutSpec('cmdShiftA', isMacOS: true), '⇧ ⌘ A');
    },
  );

  testWidgets(
    'custom shortcut recorder captures arbitrary key combo and saves immediately',
    (tester) async {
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
      };
      String? savedShortcut;

      mock('getPreferences', (_) => [jsonEncode(prefs)]);
      mock('updatePreferences', (args) {
        final next =
            jsonDecode((args as List).first as String) as Map<String, dynamic>;
        savedShortcut = next['shortcut'] as String?;
        prefs = {
          ...next,
          'actualShortcut': formatShortcutSpec(savedShortcut ?? ''),
        };
        return [jsonEncode(prefs)];
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SettingsView(api: CaptureHostApi())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('点击录制'), findsOneWidget);
      await tester.tap(find.text('点击录制'));
      await tester.pumpAndSettle();
      expect(find.text('正在录制…'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(savedShortcut, 'ctrl+alt+S');
      expect(find.text('点击录制'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
