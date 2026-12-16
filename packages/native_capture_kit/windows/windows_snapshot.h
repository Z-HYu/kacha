#pragma once

#include "../shared/capture_core.h"
#include <windows.h>
#include <dxgi.h>
#include <string>

namespace native_capture_kit::snapshot {

// Preserve HRESULTs until we know whether a compatibility capture is safe.
struct DxgiError : std::runtime_error {
  explicit DxgiError(HRESULT hr)
      : std::runtime_error("Desktop capture failed (DXGI " +
                           std::to_string(static_cast<ULONG>(hr)) + ")"),
        code(hr) {}
  HRESULT code;
};

inline void CheckDxgi(HRESULT hr) {
  if (FAILED(hr))
    throw DxgiError(hr);
}

template <typename Duplicate, typename Fallback>
Pixels Capture(Duplicate duplicate, Fallback fallback) {
  try {
    return duplicate();
  } catch (const DxgiError &e) {
    switch (e.code) {
    case DXGI_ERROR_UNSUPPORTED:
    case DXGI_ERROR_NOT_FOUND: // Some virtual displays have no DXGI output.
    case DXGI_ERROR_NOT_CURRENTLY_AVAILABLE:
    case DXGI_ERROR_WAIT_TIMEOUT:
    case DXGI_ERROR_ACCESS_LOST:
    case DXGI_ERROR_DEVICE_REMOVED:
    case DXGI_ERROR_DEVICE_RESET:
    case E_NOINTERFACE:
      return fallback();
    default:
      // In particular, do not retry on access denial or a locked session.
      throw;
    }
  }
}

// The desktop DC uses physical virtual-screen coordinates (including negative
// origins). A top-down DIB already has the orientation used by the editor.
inline Pixels ReadRegion(HDC source, const RECT &bounds, DWORD operation) {
  const int width = bounds.right - bounds.left;
  const int height = bounds.bottom - bounds.top;
  if (!source || width <= 0 || height <= 0)
    throw std::runtime_error("无法读取桌面，请确认显示器已连接后重试。");

  struct Surface {
    HDC dc = nullptr;
    HBITMAP bitmap = nullptr;
    HGDIOBJ previous = nullptr;
    ~Surface() {
      if (previous && previous != HGDI_ERROR)
        SelectObject(dc, previous);
      if (dc)
        DeleteDC(dc);
      if (bitmap)
        DeleteObject(bitmap);
    }
  } surface;
  surface.dc = CreateCompatibleDC(source);
  if (!surface.dc)
    throw std::runtime_error("无法创建截图设备上下文。");

  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = width;
  info.bmiHeader.biHeight = -height;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  void *bits = nullptr;
  surface.bitmap =
      CreateDIBSection(source, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (!surface.bitmap || !bits)
    throw std::runtime_error("无法分配截图位图。");
  surface.previous = SelectObject(surface.dc, surface.bitmap);
  if (!surface.previous || surface.previous == HGDI_ERROR ||
      !BitBlt(surface.dc, 0, 0, width, height, source, bounds.left, bounds.top,
              operation) ||
      !GdiFlush())
    throw std::runtime_error("兼容模式截图失败，请确认桌面已解锁并重试。");

  Pixels pixels;
  pixels.width = width;
  pixels.height = height;
  const auto *data = static_cast<const uint8_t *>(bits);
  pixels.bgra.assign(data, data + static_cast<size_t>(width) * height * 4);
  return pixels;
}

inline Pixels CaptureDesktop(const RECT &bounds) {
  struct Screen {
    HDC dc = GetDC(nullptr);
    ~Screen() {
      if (dc)
        ReleaseDC(nullptr, dc);
    }
  } screen;
  return ReadRegion(screen.dc, bounds, SRCCOPY | CAPTUREBLT);
}

} // namespace native_capture_kit::snapshot
