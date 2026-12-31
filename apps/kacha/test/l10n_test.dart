import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kacha/l10n.dart';

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test(
    'macOS editor and settings labels keep Command symbols and menu bar copy',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(AppStrings.zh.undo, '撤销 ⌘Z');
      expect(AppStrings.zh.redo, '重做 ⌘⇧Z');
      expect(AppStrings.zh.actionSavePng, '保存 PNG ⌘S');
      expect(AppStrings.en.undo, 'Undo ⌘Z');
      expect(AppStrings.zh.autoSaveHintShort, contains('⌘S'));
      expect(AppStrings.zh.launchAtLoginSubtitle(false), contains('菜单栏'));
      expect(AppStrings.en.launchAtLoginSubtitle(false), contains('menu bar'));
    },
  );

  test(
    'Windows editor and settings labels use Ctrl shortcuts and tray copy',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(AppStrings.zh.undo, '撤销 Ctrl+Z');
      expect(AppStrings.zh.redo, '重做 Ctrl+Shift+Z');
      expect(AppStrings.zh.actionSavePng, '保存 PNG Ctrl+S');
      expect(AppStrings.en.actionSavePng, 'Save PNG Ctrl+S');
      expect(AppStrings.zh.autoSaveHintShort, contains('Ctrl+S'));
      expect(AppStrings.zh.autoSaveHintShort, isNot(contains('⌘')));
      expect(AppStrings.zh.autoSaveSubtitle(''), contains('Ctrl+S'));
      expect(AppStrings.zh.launchAtLoginSubtitle(false), contains('系统托盘'));
      expect(
        AppStrings.en.launchAtLoginSubtitle(false),
        contains('system tray'),
      );
      expect(
        AppStrings.zh.launchAtLoginSubtitle(false),
        isNot(contains('菜单栏')),
      );
    },
  );
}
