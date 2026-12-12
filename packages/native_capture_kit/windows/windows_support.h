#pragma once
#include <windows.h>
#include <string>
#include <vector>
#include <memory>
#include <stdexcept>
#include <flutter/encodable_value.h>
#include "capture_api.g.h"
namespace native_capture_kit {
struct Pixels { int width=0, height=0; std::vector<uint8_t> bgra; };
std::wstring Wide(const std::string& text);
std::string Utf8(const std::wstring& text);
void Check(HRESULT hr);
Pixels CaptureMonitor(HMONITOR monitor);
Pixels LoadImageFile(const std::wstring& path);
Pixels LoadImageBytes(const std::vector<uint8_t>& bytes);
Pixels Crop(const Pixels& source,int x,int y,int width,int height);
void Redact(Pixels& source,const flutter::EncodableList& regions,double scale,double offset_x=0,double offset_y=0);
void Composite(Pixels& base,const Pixels& overlay);
void SavePng(const Pixels& image,const std::wstring& path);
void CopyImage(const Pixels& image,HWND owner);
std::wstring TempFile(const std::wstring& extension);
std::wstring SaveDialog(HWND owner,const std::wstring& extension);
std::wstring FolderDialog(HWND owner);
void PaintPixels(HDC dc,const RECT& rect,const Pixels& pixels);
std::vector<uint8_t> Rgba(const Pixels& image);
}
