#ifndef FLUTTER_PLUGIN_NATIVE_CAPTURE_KIT_PLUGIN_H_
#define FLUTTER_PLUGIN_NATIVE_CAPTURE_KIT_PLUGIN_H_
#include "capture_api.g.h"
#include <flutter/plugin_registrar_windows.h>
#include <memory>

namespace native_capture_kit {
class NativeCaptureKitPlugin : public flutter::Plugin,
                               public kacha::CaptureHostApi {
public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar);
  explicit NativeCaptureKitPlugin(flutter::PluginRegistrarWindows *registrar);
  ~NativeCaptureKitPlugin() override;
  kacha::ErrorOr<kacha::CaptureCapabilities> Capabilities() override;
  kacha::ErrorOr<kacha::CapturePermission>
  CheckScreenCapturePermission() override;
  std::optional<kacha::FlutterError> OpenScreenCaptureSettings() override;
  std::optional<kacha::FlutterError>
  ShowPermissionDragHelper(const std::string &kind) override;
  std::optional<kacha::FlutterError> RevealCurrentApp() override;
  kacha::ErrorOr<bool> RequestAutoScrollAccess() override;
  void
  StartCaptureSession(bool from_hotkey,
                      std::function<void(kacha::ErrorOr<kacha::CaptureSession>)>
                          result) override;
  std::optional<kacha::FlutterError>
  EndCaptureSession(const std::string &session_id) override;
  std::optional<kacha::FlutterError> SetSelectionLocked(bool locked) override;
  void DetectCaptureRegions(
      const std::string &session_id, const std::string &display_id,
      std::function<void(kacha::ErrorOr<flutter::EncodableList>)> result)
      override;
  kacha::ErrorOr<kacha::PixelPatch>
  SamplePixelPatch(const std::string &session_id, const std::string &display_id,
                   double logical_x, double logical_y, int64_t radius) override;
  void ExportAnnotatedImage(
      const kacha::ExportRequest &request,
      std::function<void(kacha::ErrorOr<std::optional<std::string>>)> result)
      override;
  void RecognizeTextFromFile(
      const std::string &image_path,
      std::function<void(kacha::ErrorOr<std::string>)> result) override;
  std::optional<kacha::FlutterError>
  CreatePinWindow(const std::string &image_path, double device_pixel_ratio,
                  const flutter::EncodableList *logical_bounds) override;
  std::optional<kacha::FlutterError>
  CopyImageFile(const std::string &path) override;
  kacha::ErrorOr<int64_t>
  RenderRedactedPreview(const std::string &, const std::string &,
                        const flutter::EncodableList &) override;
  void StartLiveCapture(
      const kacha::LiveCaptureConfig &,
      std::function<void(std::optional<kacha::FlutterError>)>) override;
  void FinishLiveCapture(
      bool,
      std::function<void(kacha::ErrorOr<std::optional<std::string>>)>) override;
  kacha::ErrorOr<std::string> GetPreferences() override;
  void
  UpdatePreferences(const std::string &,
                    std::function<void(kacha::ErrorOr<std::string>)>) override;
  void PickAutoSaveFolder(
      std::function<void(kacha::ErrorOr<std::optional<std::string>>)>) override;
  kacha::ErrorOr<std::string> GetAiKey() override;
  std::optional<kacha::FlutterError> SetAiKey(const std::string &) override;
  void EditImage(
      const std::string &,
      std::function<void(kacha::ErrorOr<kacha::CaptureSession>)>) override;
  std::optional<kacha::FlutterError> RevealFile(const std::string &) override;
  struct Impl;

private:
  std::unique_ptr<Impl> impl_;
};
} // namespace native_capture_kit
#endif
