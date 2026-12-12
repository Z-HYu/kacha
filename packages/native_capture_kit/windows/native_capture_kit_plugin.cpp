#include "native_capture_kit_plugin.h"
namespace native_capture_kit {
namespace {
kacha::FlutterError Pending() {
  return kacha::FlutterError("unsupported", "Windows native capture is not implemented in this preview.");
}
}
void NativeCaptureKitPlugin::RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar) {
  auto plugin = std::make_unique<NativeCaptureKitPlugin>(registrar->messenger());
  kacha::CaptureHostApi::SetUp(registrar->messenger(), plugin.get());
  registrar->AddPlugin(std::move(plugin));
}
NativeCaptureKitPlugin::NativeCaptureKitPlugin(flutter::BinaryMessenger* messenger) : messenger_(messenger) {}
NativeCaptureKitPlugin::~NativeCaptureKitPlugin() { kacha::CaptureHostApi::SetUp(messenger_, nullptr); }
kacha::ErrorOr<kacha::CaptureCapabilities> NativeCaptureKitPlugin::Capabilities() {
  return kacha::CaptureCapabilities(false, false, false);
}
kacha::ErrorOr<kacha::CapturePermission> NativeCaptureKitPlugin::CheckScreenCapturePermission() { return kacha::CapturePermission::kNotDetermined; }
std::optional<kacha::FlutterError> NativeCaptureKitPlugin::OpenScreenCaptureSettings() { return Pending(); }
void NativeCaptureKitPlugin::StartCaptureSession(bool, std::function<void(kacha::ErrorOr<kacha::CaptureSession>)> result) { result(Pending()); }
std::optional<kacha::FlutterError> NativeCaptureKitPlugin::EndCaptureSession(const std::string&) { return std::nullopt; }
std::optional<kacha::FlutterError> NativeCaptureKitPlugin::SetSelectionLocked(bool) { return Pending(); }
void NativeCaptureKitPlugin::DetectCaptureRegions(const std::string&, const std::string&,
  std::function<void(kacha::ErrorOr<flutter::EncodableList>)> result) { result(Pending()); }
kacha::ErrorOr<kacha::PixelPatch> NativeCaptureKitPlugin::SamplePixelPatch(const std::string&, const std::string&, double, double, int64_t) { return Pending(); }
void NativeCaptureKitPlugin::ExportAnnotatedImage(const kacha::ExportRequest&,
  std::function<void(kacha::ErrorOr<std::optional<std::string>>)> result) { result(Pending()); }
void NativeCaptureKitPlugin::RecognizeTextFromFile(const std::string&,
  std::function<void(kacha::ErrorOr<std::string>)> result) { result(Pending()); }
std::optional<kacha::FlutterError> NativeCaptureKitPlugin::CreatePinWindow(const std::string&, double) { return Pending(); }
}  // namespace native_capture_kit
