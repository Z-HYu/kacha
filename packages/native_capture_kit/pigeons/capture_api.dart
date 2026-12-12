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
  });
  bool screenshot;
  bool ocr;
  bool pin;
  String? captureShortcut;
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
    required this.saveToFile,
    required this.copyToClipboard,
  });
  String sessionId;
  String displayId;
  List<double> cropRectLogical;
  double devicePixelRatio;
  Uint8List? annotationOverlayPng;
  bool saveToFile;
  bool copyToClipboard;
}

@HostApi()
abstract class CaptureHostApi {
  CaptureCapabilities capabilities();
  CapturePermission checkScreenCapturePermission();
  void openScreenCaptureSettings();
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
  @async
  String? exportAnnotatedImage(ExportRequest request);
  @async
  String recognizeTextFromFile(String imagePath);
  void createPinWindow(String imagePath, double devicePixelRatio);
}

@FlutterApi()
abstract class CaptureFlutterApi {
  void onGlobalHotkeyTriggered();
  void onActiveDisplayChanged(String displayId);
  void onCaptureInterrupted(String reason);
}
