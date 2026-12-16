#include "../packages/native_capture_kit/windows/windows_snapshot.h"
#include <cassert>
#include <iostream>

using namespace native_capture_kit;

int main() {
  // Use a synthetic display so this also runs without an interactive desktop.
  HDC source = CreateCompatibleDC(nullptr);
  assert(source);
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = 5;
  info.bmiHeader.biHeight = -4;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  void *bits = nullptr;
  auto bitmap = CreateDIBSection(source, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  assert(bitmap && bits);
  auto old = SelectObject(source, bitmap);
  assert(old && old != HGDI_ERROR);
  // Map virtual desktop (-3,-2) to bitmap (1,1), exercising a left-hand screen.
  assert(SetViewportOrgEx(source, 4, 3, nullptr));
  assert(SetPixelV(source, -3, -2, RGB(255, 1, 2)));
  assert(SetPixelV(source, -1, -1, RGB(3, 4, 255)));

  int retries = 0;
  auto fallback = [&] {
    ++retries;
    return snapshot::ReadRegion(source, RECT{-3, -2, 0, 0}, SRCCOPY);
  };
  auto capture = [&](HRESULT hr) {
    return snapshot::Capture([&] {
      snapshot::CheckDxgi(hr);
      return Pixels{1, 1, {10, 20, 30, 255}};
    }, fallback);
  };
  assert(capture(S_OK).width == 1 && retries == 0);
  static_assert(static_cast<ULONG>(DXGI_ERROR_UNSUPPORTED) == 2289696772UL);
  auto p = capture(DXGI_ERROR_UNSUPPORTED);
  assert(retries == 1 && p.width == 3 && p.height == 2 && p.bgra.size() == 24);
  assert(p.bgra[0] == 2 && p.bgra[1] == 1 && p.bgra[2] == 255);
  assert(p.bgra[20] == 255 && p.bgra[21] == 4 && p.bgra[22] == 3);
  assert(capture(DXGI_ERROR_WAIT_TIMEOUT).width == 3 && retries == 2);
  const HRESULT denied[] = {E_ACCESSDENIED, DXGI_ERROR_SESSION_DISCONNECTED,
                            E_FAIL};
  for (HRESULT hr : denied) {
    try {
      capture(hr);
      assert(false);
    } catch (const snapshot::DxgiError &error) {
      assert(error.code == hr && retries == 2);
    }
  }
  SelectObject(source, old);
  DeleteObject(bitmap);
  DeleteDC(source);
  std::cout << "DXGI fallback, desktop offsets, BGRA and error handling passed\n";
}
