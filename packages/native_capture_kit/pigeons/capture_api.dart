import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'packages/native_capture_kit/lib/src/capture_api.g.dart',
    swiftOut:
        'packages/native_capture_kit/macos/native_capture_kit/Sources/native_capture_kit/CaptureApi.g.swift',
    cppHeaderOut: 'packages/native_capture_kit/windows/capture_api.g.h',
    cppSourceOut: 'packages/native_capture_kit/windows/capture_api.g.cpp',
    cppOptions: CppOptions(namespace: 'kacha'),
    dartPackageName: 'native_capture_kit',
  ),
)
enum CapturePermission { granted, notDetermined }

class CaptureCapabilities {
  CaptureCapabilities({
    required this.screenshot,
    required this.ocr,
    required this.pin,
    this.captureShortcut,
    this.liveCapture,
    this.settings,
  });
  bool screenshot;
  bool ocr;
  bool pin;
  String? captureShortcut;
  bool? liveCapture;
  bool? settings;
}

class DisplaySnapshot {
  DisplaySnapshot({
    required this.displayId,
    required this.textureId,
    required this.logicalX,
    required this.logicalY,
    required this.logicalWidth,
    required this.logicalHeight,
    required this.devicePixelRatio,
    this.regions,
  });
  String displayId;
  int textureId;
  double logicalX;
  double logicalY;
  double logicalWidth;
  double logicalHeight;
  double devicePixelRatio;
  List<CaptureRegion>? regions;
}

// Display-local logical coordinates, with the origin at the top left.
// Window regions arrive front to back; no window titles or text are transmitted.
class CaptureRegion {
  CaptureRegion({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.kind,
  });
  double x;
  double y;
  double width;
  double height;
  String kind;
}

class CaptureSession {
  CaptureSession({
    required this.sessionId,
    required this.activeDisplayId,
    required this.displays,
  });
  String sessionId;
  String activeDisplayId;
  List<DisplaySnapshot> displays;
}

class PixelPatch {
  PixelPatch({
    required this.centerHex,
    required this.rgbaBytes,
    required this.sideLength,
  });
  String centerHex;
  Uint8List rgbaBytes;
  int sideLength;
}

class ExportRequest {
  ExportRequest({
    required this.sessionId,
    required this.displayId,
    required this.cropRectLogical,
    required this.devicePixelRatio,
    this.annotationOverlayPng,
    this.redactions,
    required this.saveToFile,
    required this.copyToClipboard,
  });
  String sessionId;
  String displayId;
  List<double> cropRectLogical;
  double devicePixelRatio;
  Uint8List? annotationOverlayPng;
  List<CaptureRegion>? redactions;
  bool saveToFile;
  bool copyToClipboard;
}

class LiveCaptureConfig {
  LiveCaptureConfig({
    required this.sessionId,
    required this.displayId,
    required this.rect,
    required this.mode,
    required this.systemAudio,
    required this.microphone,
    required this.fps,
  });
  String sessionId;
  String displayId;
  List<double> rect;
  String mode;
  bool systemAudio;
  bool microphone;
  int fps;
}

@HostApi()
abstract class CaptureHostApi {
  CaptureCapabilities capabilities();
  CapturePermission checkScreenCapturePermission();
  void openScreenCaptureSettings();
  void showPermissionDragHelper(String kind);
  void revealCurrentApp();
  bool requestAutoScrollAccess();
  @async
  CaptureSession startCaptureSession(bool fromHotkey);
  void endCaptureSession(String sessionId);
  void setSelectionLocked(bool locked);
  @async
  List<CaptureRegion> detectCaptureRegions(String sessionId, String displayId);
  PixelPatch samplePixelPatch(
    String sessionId,
    String displayId,
    double logicalX,
    double logicalY,
    int radius,
  );
  int renderRedactedPreview(
    String sessionId,
    String displayId,
    List<CaptureRegion> redactions,
  );
  @async
  String? exportAnnotatedImage(ExportRequest request);
  @async
  String recognizeTextFromFile(String imagePath);
  void createPinWindow(
    String imagePath,
    double devicePixelRatio,
    List<double>? logicalBounds,
  );
  void copyImageFile(String path);
  @async
  void startLiveCapture(LiveCaptureConfig config);
  @async
  String? finishLiveCapture(bool cancel);
  String getPreferences();
  @async
  String updatePreferences(String json);
  @async
  String? pickAutoSaveFolder();
  String getAiKey();
  void setAiKey(String key);
  @async
  CaptureSession editImage(String imagePath);
  void revealFile(String path);
}

@FlutterApi()
abstract class CaptureFlutterApi {
  void onGlobalHotkeyTriggered();
  void onActiveDisplayChanged(String displayId);
  void onCaptureInterrupted(String reason);
  void onLiveCaptureProgress(
    String mode,
    int height,
    double seconds,
    String message,
  );
  void onLiveCaptureCompleted(String path, String mode);
  void onPinAction(String path, String action);
}
