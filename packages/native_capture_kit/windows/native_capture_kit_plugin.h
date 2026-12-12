#ifndef FLUTTER_PLUGIN_NATIVE_CAPTURE_KIT_PLUGIN_H_
#define FLUTTER_PLUGIN_NATIVE_CAPTURE_KIT_PLUGIN_H_
#include <flutter/plugin_registrar_windows.h>
#include "capture_api.g.h"
#include <memory>

namespace native_capture_kit {
// Compile the same generated contract on Windows from M0. Capabilities are
// explicit until the DXGI backend is implemented; the UI never offers fake capture.
class NativeCaptureKitPlugin : public flutter::Plugin, public kacha::CaptureHostApi {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);
  explicit NativeCaptureKitPlugin(flutter::BinaryMessenger* messenger);
  ~NativeCaptureKitPlugin() override;
  kacha::ErrorOr<kacha::CaptureCapabilities> Capabilities() override;
  kacha::ErrorOr<kacha::CapturePermission> CheckScreenCapturePermission() override;
  std::optional<kacha::FlutterError> OpenScreenCaptureSettings() override;
  void StartCaptureSession(bool from_hotkey, std::function<void(kacha::ErrorOr<kacha::CaptureSession>)> result) override;
  std::optional<kacha::FlutterError> EndCaptureSession(const std::string& session_id) override;
  std::optional<kacha::FlutterError> SetSelectionLocked(bool locked) override;
  void DetectCaptureRegions(const std::string& session_id, const std::string& display_id,
    std::function<void(kacha::ErrorOr<flutter::EncodableList>)> result) override;
  kacha::ErrorOr<kacha::PixelPatch> SamplePixelPatch(const std::string& session_id,
    const std::string& display_id, double logical_x, double logical_y, int64_t radius) override;
  void ExportAnnotatedImage(const kacha::ExportRequest& request,
    std::function<void(kacha::ErrorOr<std::optional<std::string>>)> result) override;
  void RecognizeTextFromFile(const std::string& image_path,
    std::function<void(kacha::ErrorOr<std::string>)> result) override;
  std::optional<kacha::FlutterError> CreatePinWindow(const std::string& image_path,
    double device_pixel_ratio) override;
 private:
  flutter::BinaryMessenger* messenger_;
};
}  // namespace native_capture_kit
#endif
