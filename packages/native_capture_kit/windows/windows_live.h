#pragma once
#include "windows_support.h"
#include <functional>
#include <memory>
namespace native_capture_kit {
class WindowsLive : public std::enable_shared_from_this<WindowsLive> {
public:
  WindowsLive();
  ~WindowsLive();
  void Start(HMONITOR monitor, const RECT &crop, const std::string &mode,
             int fps, bool system_audio, bool microphone);
  std::wstring Finish(bool cancel);
  std::function<void(int, double, const std::string &)> progress;
  std::function<void(const std::string &)> failed;

private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};
} // namespace native_capture_kit
