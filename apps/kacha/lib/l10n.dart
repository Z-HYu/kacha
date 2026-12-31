import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Supported UI language codes persisted in native preferences.
Locale? localeFromPreference(String? code) => switch (code) {
  'zh' => const Locale('zh'),
  'en' => const Locale('en'),
  _ => null,
};

/// Resolves device locales to Chinese for zh-* and English for everything else.
Locale resolveAppLocale(Locale? locale, Iterable<Locale> supported) {
  if (locale != null && locale.languageCode.toLowerCase().startsWith('zh')) {
    return const Locale('zh');
  }
  return const Locale('en');
}

bool get _macUi => defaultTargetPlatform == TargetPlatform.macOS;

class AppStrings {
  const AppStrings._(this.isZh);
  final bool isZh;

  static const zh = AppStrings._(true);
  static const en = AppStrings._(false);

  static const supportedLocales = [Locale('zh'), Locale('en')];
  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ?? zh;

  // Brand & Navigation
  String get appTitle => isZh ? 'Kacha · 咔嚓' : 'Kacha';
  String get tagline => isZh ? '留住每一个灵感' : 'Capture every spark';
  String get navDashboard => isZh ? '工作台' : 'Workspace';
  String get navSettings => isZh ? '设置' : 'Settings';
  String get privacyHeading => isZh ? '你的屏幕，只属于你' : 'Your screen stays yours';
  String get privacySubtitle =>
      isZh ? '截图与文字识别均在本机处理' : 'Captures and OCR run locally on device';
  String get nativeCaptureMac =>
      isZh ? '●  macOS 原生捕获' : '●  macOS Native Capture';
  String get nativeCaptureWin =>
      isZh ? '●  Windows 原生捕获' : '●  Windows Native Capture';

  // Dashboard Hero
  String get heroTitle => isZh ? '好想法，咔嚓一下。' : 'Great ideas, in a snap.';
  String get heroSubtitle => isZh
      ? '截取、标注、分享。把眼前的精彩留下来。'
      : 'Capture, annotate, and share—fast and offline.';
  String get cardTitle => isZh ? '随手一截，清晰如初' : 'Pixel-sharp captures';
  String get cardSubtitle => isZh
      ? '自由框选屏幕区域，支持自动识别、原位文字标注与原生像素马赛克。'
      : 'Snap regions automatically, add inline text, and blur privately at native resolution.';
  String get startCapture => isZh ? '开始截图' : 'Start Capture';
  String get processing => isZh ? '正在处理…' : 'Working…';
  String shortcutHintMac(String? shortcut) => shortcut == null
      ? (isZh
            ? '快捷键已被占用，可在左侧「设置」切换或使用菜单栏截图'
            : 'Shortcut in use—change it in Settings or use the menu bar')
      : (isZh ? '也可以按  $shortcut  随时唤起' : 'Or press  $shortcut  anytime');
  String shortcutHintWin(String? shortcut) => isZh
      ? '快捷键：${shortcut ?? '使用托盘截图'}'
      : 'Shortcut: ${shortcut ?? 'Use system tray'}';

  // Permission Banner
  String get permissionMissingError => isZh
      ? '尚未获得屏幕录制权限。请点击“开启屏幕录制权限”，可拖拽应用图标直接添加到系统设置列表。'
      : 'Screen Recording permission is required. Click "Grant Screen Recording" and drag Kacha into System Settings.';
  String get permissionCardTitle =>
      isZh ? '需要屏幕录制权限' : 'Screen Recording Permission Needed';
  String get permissionCardBodyMac => isZh
      ? '打开系统设置后，可直接拖动悬浮卡片中的 Kacha 图标到「录屏与系统录音」列表完成添加。授权后如系统提示，请重启应用。'
      : 'After System Settings opens, drag the Kacha icon from the floating helper card into Screen & System Audio Recording, then relaunch if prompted.';
  String get permissionCardBodyOther => isZh
      ? '截屏需要屏幕录制权限。授权后，请按系统提示退出并重开本应用。'
      : 'Screen Recording permission is required. Relaunch Kacha after granting access.';
  String get revealInFinder => isZh ? '在 Finder 显示' : 'Reveal in Finder';
  String get grantScreenPermission =>
      isZh ? '开启屏幕录制权限' : 'Grant Screen Recording';

  // Dashboard Features & Live Capture Actions
  String get featureOcrTitle => isZh ? '提取文字' : 'Extract Text';
  String get featureOcrSubtitle =>
      isZh ? '中英识别 · 本地完成' : 'Offline OCR · On device';
  String get featurePinTitle => isZh ? '置顶贴图' : 'Pin to Screen';
  String get featurePinSubtitle =>
      isZh ? '无边框悬浮 · 滚轮缩放' : 'Borderless float · Scroll to zoom';
  String get featureAiTitle => isZh ? '截图询问 AI' : 'Ask AI';
  String get featureAiSubtitle =>
      isZh ? 'OCR 优先 · 明确确认再发' : 'OCR-first · Explicit send';
  String get actionAutoScroll => isZh ? '自动长截图' : 'Scrolling Capture';
  String get actionRecordMp4 => isZh ? '录制 MP4' : 'Record MP4';
  String get actionRecordMov => isZh ? '录制 MOV' : 'Record MOV';
  String get actionRecordGif => isZh ? '录制 GIF' : 'Record GIF';
  String get finishAction => isZh ? '完成' : 'Finish';
  String get showInFolder => isZh ? '在文件夹中显示' : 'Show in Folder';

  // Recent Captures
  String get recentTitle => isZh ? '本次截图' : 'Recent Captures';
  String get recentHint => isZh ? '点击卡片可重新标注' : 'Click any card to annotate';
  String recentCount(int n) => isZh ? '$n 个片段' : '$n items';
  String get recentEmpty =>
      isZh ? '还没有截图，从一个灵感开始吧' : 'No captures yet—start with a snap.';
  String get fileMoved => isZh ? '文件已移动' : 'File moved';
  String get reannotate => isZh ? '重新标注' : 'Annotate';
  String get copy => isZh ? '复制' : 'Copy';
  String get pin => isZh ? '贴图' : 'Pin';
  String get revealFile => isZh ? '显示文件' : 'Reveal';
  String get remove => isZh ? '移除' : 'Remove';

  // OCR Dialog
  String get ocrTitle => isZh ? '识别到的文字' : 'Recognized Text';
  String get ocrEmpty => isZh
      ? '没有识别到文字，试试更清晰的区域。'
      : 'No text detected. Try selecting a clearer region.';
  String get close => isZh ? '关闭' : 'Close';
  String get copyText => isZh ? '复制文字' : 'Copy Text';

  // Capture Editor
  String get modeRegion => isZh ? '区域截图' : 'Screenshot';
  String get modeScroll => isZh ? '长截图' : 'Scrolling';
  String get modeRecord => isZh ? '录屏' : 'Record';
  String get modeGif => 'GIF';
  String get toolMove => isZh ? '移动选区' : 'Select / Move';
  String get toolRect => isZh ? '方框' : 'Rectangle';
  String get toolArrow => isZh ? '箭头' : 'Arrow';
  String get toolPen => isZh ? '画笔' : 'Pen';
  String get toolText => isZh ? '文字标注' : 'Text';
  String get toolMosaic => isZh ? '马赛克' : 'Mosaic';
  String get toolBlur => isZh ? '模糊' : 'Blur';
  List<String> get strokeLabels =>
      isZh ? const ['细', '中', '粗'] : const ['Fine', 'Medium', 'Bold'];
  String get toolColor => isZh ? '标注颜色' : 'Color';
  String get deleteSelected => isZh ? '删除选中 Delete' : 'Delete Selected';
  String get undo => _macUi
      ? (isZh ? '撤销 ⌘Z' : 'Undo ⌘Z')
      : (isZh ? '撤销 Ctrl+Z' : 'Undo Ctrl+Z');
  String get redo => _macUi
      ? (isZh ? '重做 ⌘⇧Z' : 'Redo ⌘⇧Z')
      : (isZh ? '重做 Ctrl+Shift+Z' : 'Redo Ctrl+Shift+Z');
  String get clearAnnotations => isZh ? '清除标注' : 'Clear Annotations';
  String get reselect => isZh ? '重新框选' : 'Reselect';
  String get actionOcr => isZh ? '提取文字' : 'Extract Text';
  String get actionAskAi => isZh ? '询问 AI' : 'Ask AI';
  String get actionPin => isZh ? '贴图' : 'Pin';
  String get actionSavePng => _macUi
      ? (isZh ? '保存 PNG ⌘S' : 'Save PNG ⌘S')
      : (isZh ? '保存 PNG Ctrl+S' : 'Save PNG Ctrl+S');
  String get cancelEsc => isZh ? '取消 Esc' : 'Cancel Esc';
  String get primaryPin => isZh ? '置顶' : 'Pin';
  String get primarySave => isZh ? '保存' : 'Save';
  String get startAutoScroll => isZh ? '开始自动长截图' : 'Start Scrolling Capture';
  String get startRecording => isZh ? '开始录制' : 'Start Recording';
  String get optSystemAudio => isZh ? '系统音' : 'System Audio';
  String get optMicrophone => isZh ? '麦克风' : 'Mic';
  String get inlineTextHint => isZh ? '输入文字…' : 'Type text…';
  String get dragPosition => isZh ? '拖动位置' : 'Drag to move';
  String get tabSwitchHint => isZh ? ' · Tab 切换' : ' · Tab to cycle';
  String copiedHexLabel(String hex) => isZh ? '已复制 $hex' : 'Copied $hex';
  String hexCopyHint(String hex) => isZh ? '$hex · C 复制' : '$hex · C to copy';
  String get privacyPreviewFailed => isZh
      ? '隐私滤镜预览失败，请撤销后重试。'
      : 'Privacy filter preview failed. Undo and retry.';

  // Region Kind Labels
  String regionLabel(String kind) => switch (kind) {
    'window' => isZh ? '窗口' : 'Window',
    'rectangle' => isZh ? '区块' : 'Region',
    'text' => isZh ? '文字段落' : 'Text',
    _ => isZh ? '整个屏幕' : 'Full Screen',
  };

  // Auto-Scroll Permission Dialog
  String get allowAutoScrollTitle =>
      isZh ? '允许自动滚动' : 'Allow Automatic Scrolling';
  String get allowAutoScrollBody => isZh
      ? 'Kacha 需要辅助功能权限才能自动滚动窗口。\n点击「前往授权」后，可直接拖动悬浮卡片中的 Kacha 图标添加到系统设置的「辅助功能」列表。'
      : 'Kacha needs Accessibility access to scroll the selected window automatically.\nClick "Grant Access" and drag the Kacha icon from the helper card into Accessibility.';
  String get cancel => isZh ? '取消' : 'Cancel';
  String get goGrant => isZh ? '前往授权' : 'Grant Access';

  // Settings Page
  String get settingsTitle => isZh ? '设置' : 'Settings';
  String get settingsSubtitle =>
      isZh ? '常规项修改后即时生效，无需手动保存。' : 'General preferences apply immediately.';
  String get sectionGeneral => isZh ? '截图与系统' : 'Capture & System';
  String get languageLabel => isZh ? '界面语言' : 'Language';
  String get languageSubtitle =>
      isZh ? '切换后立即生效，无需重启应用' : 'Applies immediately without restarting';
  String get languageSystem => isZh ? '跟随系统' : 'System';
  String get languageZh => '简体中文';
  String get languageEn => 'English';
  String get shortcutLabel => isZh ? '全局截图快捷键' : 'Global Capture Shortcut';
  String get shortcutSubtitle =>
      isZh ? '随时唤起截屏、标注与置顶贴图' : 'Trigger capture, annotation, and pin anytime';
  String get shortcutPressHint =>
      isZh ? '按下组合键（Esc 取消）' : 'Press shortcut (Esc cancels)';
  String get shortcutRecording => isZh ? '正在录制…' : 'Recording…';
  String get shortcutClickToRecord => isZh ? '点击录制' : 'Click to record';
  String get shortcutResetDefault => isZh ? '恢复默认' : 'Reset to Default';
  String shortcutInvalidWarning(bool isMacOS) => isMacOS
      ? (isZh
            ? '请配合 ⌘ / ⌃ / ⌥ 修饰键按下字母/数字，或直接按 F1–F12 功能键'
            : 'Include ⌘ / ⌃ / ⌥ with a key, or press F1–F12 directly')
      : (isZh
            ? '请配合 Ctrl / Alt 修饰键按下字母/数字，或直接按 F1–F12 功能键'
            : 'Include Ctrl / Alt with a key, or press F1–F12 directly');
  String shortcutActiveHint(String actual) => actual.isEmpty
      ? (isZh
            ? '当前快捷键被其他应用占用，请点击右侧重新录制'
            : 'Shortcut is in use by another app—record another combo')
      : (isZh ? '当前实际生效：$actual' : 'Active shortcut: $actual');

  String get autoSaveTitle => isZh ? '自动保存到文件夹' : 'Auto-Save to Folder';
  String get autoSaveHintShort => _macUi
      ? (isZh
            ? '复制截图或录屏完成后自动归档；按 ⌘S 仍可单独另存'
            : 'Archive copies & recordings automatically; ⌘S still opens Save As')
      : (isZh
            ? '复制截图或录屏完成后自动归档；按 Ctrl+S 仍可单独另存'
            : 'Archive copies & recordings automatically; Ctrl+S still opens Save As');
  String get autoSaveUnset =>
      isZh ? '尚未选择自动保存目录' : 'No auto-save folder selected';
  String get chooseFolderShort => isZh ? '选择文件夹' : 'Choose…';
  String get changeFolder => isZh ? '更改…' : 'Change…';
  String autoSaveSubtitle(String path) => path.isEmpty
      ? (_macUi
            ? (isZh
                  ? '尚未选择文件夹；按 ⌘S 仍可单独另存为'
                  : 'No folder chosen yet; ⌘S still opens Save As')
            : (isZh
                  ? '尚未选择文件夹；按 Ctrl+S 仍可单独另存为'
                  : 'No folder chosen yet; Ctrl+S still opens Save As'))
      : (_macUi
            ? (isZh ? '$path（按 ⌘S 仍可单独另存为）' : '$path (⌘S still opens Save As)')
            : (isZh
                  ? '$path（按 Ctrl+S 仍可单独另存为）'
                  : '$path (Ctrl+S still opens Save As)'));
  String get chooseAutoSaveFolder =>
      isZh ? '选择自动保存文件夹' : 'Choose Auto-Save Folder';
  String get launchAtLoginTitle =>
      isZh ? '登录后启动 Kacha' : 'Launch Kacha at Login';
  String launchAtLoginSubtitle(bool approvalRequired) => approvalRequired
      ? (isZh
            ? '请在系统设置的登录项中批准'
            : 'Approve Kacha in System Settings → Login Items')
      : (_macUi
            ? (isZh ? '启动后静默驻留菜单栏' : 'Starts quietly in the menu bar')
            : (isZh ? '启动后静默驻留系统托盘' : 'Starts quietly in the system tray'));

  String get sectionAiTitle =>
      isZh ? 'AI · 自带密钥（可选）' : 'AI · Bring Your Own Key (Optional)';
  String get aiStatusReady => isZh ? '已配置' : 'Configured';
  String get aiStatusUnset => isZh ? '未配置' : 'Not configured';
  String get sectionAiSubtitle => isZh
      ? '仅在点击「发送」时提交内容。支持远端 HTTPS 或本机 http://localhost 服务（如 Ollama）；留空即关闭，不影响本地功能。'
      : 'Content is only sent when you click Send. Supports HTTPS or local http://localhost (e.g. Ollama). Leave blank to disable.';
  String get aiEndpointLabel =>
      isZh ? '接口地址（兼容 Chat Completions）' : 'Endpoint URL (Chat Completions)';
  String get aiEndpointHint => 'https://api.openai.com/v1/chat/completions';
  String get aiModelLabel => isZh ? '模型名称' : 'Model Name';
  String get aiModelHint =>
      isZh ? '例如 gpt-4o-mini、qwen2.5-vl' : 'e.g. gpt-4o-mini, llama3.2-vision';
  String get aiKeyLabelShort => 'API Key';
  String aiKeyPlaceholder(bool configured) => configured
      ? (isZh ? '已安全保存，留空保持原值' : 'Saved securely — leave blank to keep')
      : (isZh ? 'sk-…（本机服务可留空）' : 'sk-… (optional for localhost)');
  String aiKeyLabel(bool configured) => configured
      ? (isZh ? 'API Key 已保存；留空保持原值' : 'API Key saved; leave blank to keep')
      : (isZh
            ? 'API Key（保存到系统凭据库；本机服务可留空）'
            : 'API Key (stored in system keychain; optional for localhost)');
  String get aiToggleKeyVisibility =>
      isZh ? '显示/隐藏密钥' : 'Toggle key visibility';
  String get saveAiConfig => isZh ? '保存配置' : 'Save Config';
  String get saving => isZh ? '正在保存…' : 'Saving…';
  String get removeApiKey => isZh ? '移除密钥' : 'Remove Key';
  String get aiConfigSaved => isZh ? 'AI 配置已保存' : 'AI configuration saved';
  String get aiKeyRemoved => isZh ? '已移除 API Key' : 'API Key removed';
  String get aiInvalidEndpoint => isZh
      ? 'AI 地址需为完整 HTTPS 地址，或本机 http://localhost / 127.0.0.1 地址，且不包含用户名密码。'
      : 'AI endpoint must be a valid HTTPS URL or local http://localhost / 127.0.0.1 URL without credentials.';

  // AI Dialog
  String get aiDialogTitle => isZh ? '询问 AI' : 'Ask AI';
  String get aiDefaultPrompt => isZh ? '请总结这段内容。' : 'Summarize this capture.';
  String get aiNotConfigured => isZh
      ? '尚未配置 AI 接口或模型名称，请先在设置中完成配置。'
      : 'AI endpoint or model is not configured yet.';
  String get goToSettings => isZh ? '前往设置' : 'Open Settings';
  String get aiPromptLabel => isZh ? '你想了解什么？' : 'What would you like to know?';
  String get aiSourceLabel =>
      isZh ? '将发送的截图文字（可编辑）' : 'Extracted text to send (editable)';
  String get aiSourceHint => isZh
      ? '未识别到文字时已自动开启发送截图图片'
      : 'Image upload auto-enabled when no text is detected';
  String get aiIncludeImage => isZh ? '同时发送截图图片' : 'Also send screenshot image';
  String aiSendNotice(String host) => isZh
      ? '点击发送将把上方内容发送至 $host。'
      : 'Clicking Send transmits the content above to $host.';
  String get aiConfiguredHostFallback =>
      isZh ? '所配置的服务' : 'your configured service';
  String get aiEmptyResponse => isZh
      ? '服务没有返回文字，请检查模型与接口是否支持流式响应。'
      : 'The service returned no text. Check that the model supports streaming responses.';
  String get copyAnswer => isZh ? '复制回答' : 'Copy Answer';
  String get copiedCheck => isZh ? '已复制 ✓' : 'Copied ✓';
  String get send => isZh ? '发送' : 'Send';
  String get stop => isZh ? '停止' : 'Stop';
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'zh' || locale.languageCode == 'en';

  @override
  Future<AppStrings> load(Locale locale) => SynchronousFuture<AppStrings>(
    locale.languageCode == 'zh' ? AppStrings.zh : AppStrings.en,
  );

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}
