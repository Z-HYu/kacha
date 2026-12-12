#include "include/native_capture_kit/native_capture_kit_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "native_capture_kit_plugin.h"

void NativeCaptureKitPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  native_capture_kit::NativeCaptureKitPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
