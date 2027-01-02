#pragma once
#include "../shared/capture_core.h"
#include "capture_api.g.h"
#include <flutter/encodable_value.h>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>
#include <windows.h>
namespace native_capture_kit {

std::wstring Wide(const std::string &text);
std::string Utf8(const std::wstring &text);
void Check(HRESULT hr);
Pixels CaptureMonitor(HMONITOR monitor, const RECT &bounds);
Pixels LoadImageFile(const std::wstring &path);
Pixels LoadImageBytes(const std::vector<uint8_t> &bytes);
Pixels Crop(const Pixels &source, int x, int y, int width, int height);
void Redact(Pixels &source, const flutter::EncodableList &regions, double scale,
            double offset_x = 0, double offset_y = 0);
void Composite(Pixels &base, const Pixels &overlay);
void SavePng(const Pixels &image, const std::wstring &path);
std::vector<uint8_t> EncodePngBytes(const Pixels &image);
void CopyImage(const Pixels &image, HWND owner);
HICON LoadTrayIcon(HWND hwnd);
HWND RootWindowAtPoint(POINT point, DWORD skip_pid);
bool SendScrollWheel(POINT screen_point, int delta);
void ParkScrollCursor(POINT screen_point, POINT *previous);
void RestoreScrollCursor(POINT previous);
std::wstring TempFile(const std::wstring &extension);
std::wstring SaveDialog(HWND owner, const std::wstring &extension);
std::wstring FolderDialog(HWND owner);
void PaintPixels(HDC dc, const RECT &rect, const Pixels &pixels);
std::vector<uint8_t> Rgba(const Pixels &image);
} // namespace native_capture_kit
