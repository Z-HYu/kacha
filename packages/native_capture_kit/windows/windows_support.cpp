#include "windows_support.h"
#include "windows_snapshot.h"
#include "../shared/windows_clipboard.h"
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <d3d11.h>
#include <dwmapi.h>
#include <dxgi1_2.h>
#include <fstream>
#include <gdiplus.h>
#include <objbase.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <shobjidl.h>
#include <wrl/client.h>
using Microsoft::WRL::ComPtr;
namespace native_capture_kit {
std::wstring Wide(const std::string &text) {
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
                              static_cast<int>(text.size()), nullptr, 0);
  std::wstring result(n, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.data(),
                      static_cast<int>(text.size()), result.data(), n);
  return result;
}
std::string Utf8(const std::wstring &text) {
  int n = WideCharToMultiByte(CP_UTF8, 0, text.data(),
                              static_cast<int>(text.size()), nullptr, 0,
                              nullptr, nullptr);
  std::string result(n, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      result.data(), n, nullptr, nullptr);
  return result;
}
void Check(HRESULT hr) {
  if (FAILED(hr))
    throw std::runtime_error("Windows operation failed: " +
                             std::to_string(static_cast<unsigned long>(hr)));
}
static Pixels CaptureDxgi(HMONITOR monitor) {
  using snapshot::CheckDxgi;
  ComPtr<IDXGIFactory1> factory;
  CheckDxgi(CreateDXGIFactory1(IID_PPV_ARGS(&factory)));
  for (UINT a = 0;; ++a) {
    ComPtr<IDXGIAdapter1> adapter;
    const HRESULT adapter_hr = factory->EnumAdapters1(a, &adapter);
    if (adapter_hr == DXGI_ERROR_NOT_FOUND)
      break;
    CheckDxgi(adapter_hr);
    for (UINT o = 0;; ++o) {
      ComPtr<IDXGIOutput> output;
      const HRESULT output_hr = adapter->EnumOutputs(o, &output);
      if (output_hr == DXGI_ERROR_NOT_FOUND)
        break;
      CheckDxgi(output_hr);
      DXGI_OUTPUT_DESC desc{};
      CheckDxgi(output->GetDesc(&desc));
      if (desc.Monitor != monitor)
        continue;
      ComPtr<ID3D11Device> device;
      ComPtr<ID3D11DeviceContext> context;
      CheckDxgi(D3D11CreateDevice(
          adapter.Get(), D3D_DRIVER_TYPE_UNKNOWN, nullptr,
          D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
          &device, nullptr, &context));
      ComPtr<IDXGIOutput1> output1;
      CheckDxgi(output.As(&output1));
      ComPtr<IDXGIOutputDuplication> duplication;
      CheckDxgi(output1->DuplicateOutput(device.Get(), &duplication));
      DXGI_OUTDUPL_FRAME_INFO info{};
      ComPtr<IDXGIResource> resource;
      CheckDxgi(duplication->AcquireNextFrame(1500, &info, &resource));
      struct Release {
        IDXGIOutputDuplication *d;
        ~Release() { d->ReleaseFrame(); }
      } release{duplication.Get()};
      ComPtr<ID3D11Texture2D> texture;
      CheckDxgi(resource.As(&texture));
      D3D11_TEXTURE2D_DESC td{};
      texture->GetDesc(&td);
      td.Usage = D3D11_USAGE_STAGING;
      td.BindFlags = 0;
      td.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
      td.MiscFlags = 0;
      ComPtr<ID3D11Texture2D> staging;
      CheckDxgi(device->CreateTexture2D(&td, nullptr, &staging));
      context->CopyResource(staging.Get(), texture.Get());
      D3D11_MAPPED_SUBRESOURCE mapped{};
      CheckDxgi(context->Map(staging.Get(), 0, D3D11_MAP_READ, 0, &mapped));
      Pixels raw;
      raw.width = static_cast<int>(td.Width);
      raw.height = static_cast<int>(td.Height);
      raw.bgra.resize(static_cast<size_t>(raw.width) * raw.height * 4);
      for (int y = 0; y < raw.height; ++y)
        memcpy(raw.bgra.data() + static_cast<size_t>(y) * raw.width * 4,
               static_cast<uint8_t *>(mapped.pData) +
                   static_cast<size_t>(y) * mapped.RowPitch,
               static_cast<size_t>(raw.width) * 4);
      context->Unmap(staging.Get(), 0);
      if (desc.Rotation == DXGI_MODE_ROTATION_IDENTITY ||
          desc.Rotation == DXGI_MODE_ROTATION_UNSPECIFIED)
        return raw;
      Pixels rotated;
      rotated.width =
          desc.DesktopCoordinates.right - desc.DesktopCoordinates.left;
      rotated.height =
          desc.DesktopCoordinates.bottom - desc.DesktopCoordinates.top;
      rotated.bgra.resize(static_cast<size_t>(rotated.width) * rotated.height *
                          4);
      for (int y = 0; y < rotated.height; ++y)
        for (int x = 0; x < rotated.width; ++x) {
          int sx = x, sy = y;
          if (desc.Rotation == DXGI_MODE_ROTATION_ROTATE90) {
            sx = y;
            sy = raw.height - 1 - x;
          } else if (desc.Rotation == DXGI_MODE_ROTATION_ROTATE180) {
            sx = raw.width - 1 - x;
            sy = raw.height - 1 - y;
          } else if (desc.Rotation == DXGI_MODE_ROTATION_ROTATE270) {
            sx = raw.width - 1 - y;
            sy = x;
          }
          if (sx >= 0 && sy >= 0 && sx < raw.width && sy < raw.height)
            memcpy(
                &rotated.bgra[(static_cast<size_t>(y) * rotated.width + x) * 4],
                &raw.bgra[(static_cast<size_t>(sy) * raw.width + sx) * 4], 4);
        }
      return rotated;
    }
  }
  throw snapshot::DuplicationUnavailable{};
}
Pixels CaptureMonitor(HMONITOR monitor, const RECT &bounds) {
  return snapshot::Capture([&] { return CaptureDxgi(monitor); },
                           [&] { return snapshot::CaptureDesktop(bounds); });
}
static Pixels Decode(Gdiplus::Bitmap &bitmap) {
  if (bitmap.GetLastStatus() != Gdiplus::Ok)
    throw std::runtime_error("Invalid image");
  Pixels p;
  p.width = static_cast<int>(bitmap.GetWidth());
  p.height = static_cast<int>(bitmap.GetHeight());
  if (p.width <= 0 || p.height <= 0 ||
      static_cast<int64_t>(p.width) * p.height > 32000000)
    throw std::runtime_error("Image exceeds pixel limit");
  p.bgra.resize(static_cast<size_t>(p.width) * p.height * 4);
  Gdiplus::Rect rect(0, 0, p.width, p.height);
  Gdiplus::BitmapData data{};
  if (bitmap.LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat32bppARGB,
                      &data) != Gdiplus::Ok)
    throw std::runtime_error("Image decode failed");
  for (int y = 0; y < p.height; ++y)
    memcpy(p.bgra.data() + static_cast<size_t>(y) * p.width * 4,
           static_cast<uint8_t *>(data.Scan0) +
               static_cast<ptrdiff_t>(y) * data.Stride,
           static_cast<size_t>(p.width) * 4);
  bitmap.UnlockBits(&data);
  return p;
}
Pixels LoadImageFile(const std::wstring &path) {
  Gdiplus::Bitmap bitmap(path.c_str());
  return Decode(bitmap);
}
Pixels LoadImageBytes(const std::vector<uint8_t> &bytes) {
  ComPtr<IStream> stream;
  stream.Attach(
      SHCreateMemStream(bytes.data(), static_cast<UINT>(bytes.size())));
  if (!stream)
    throw std::runtime_error("Image memory allocation failed");
  Gdiplus::Bitmap bitmap(stream.Get());
  return Decode(bitmap);
}
Pixels Crop(const Pixels &p, int x, int y, int w, int h) {
  if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > p.width || y + h > p.height)
    throw std::runtime_error("Invalid crop");
  Pixels result;
  result.width = w;
  result.height = h;
  result.bgra.resize(static_cast<size_t>(w) * h * 4);
  for (int row = 0; row < h; ++row)
    memcpy(result.bgra.data() + static_cast<size_t>(row) * w * 4,
           p.bgra.data() + (static_cast<size_t>(y + row) * p.width + x) * 4,
           static_cast<size_t>(w) * 4);
  return result;
}
void Redact(Pixels &p, const flutter::EncodableList &regions, double scale,
            double ox, double oy) {
  for (const auto &value : regions) {
    const auto &r = std::any_cast<const kacha::CaptureRegion &>(
        std::get<flutter::CustomEncodableValue>(value));
    if (!std::isfinite(r.x()) || !std::isfinite(r.y()) ||
        !std::isfinite(r.width()) || !std::isfinite(r.height()))
      throw std::runtime_error("Invalid redaction");
    int x0 = std::clamp(static_cast<int>((r.x() - ox) * scale), 0, p.width),
        y0 = std::clamp(static_cast<int>((r.y() - oy) * scale), 0, p.height);
    int x1 = std::clamp(
            static_cast<int>(std::ceil((r.x() + r.width() - ox) * scale)), 0,
            p.width),
        y1 = std::clamp(
            static_cast<int>(std::ceil((r.y() + r.height() - oy) * scale)), 0,
            p.height);
    const auto kind = r.kind();
    const bool is_blur = kind.rfind("blur", 0) == 0;
    double custom_strength = 0;
    if (auto colon = kind.find(':'); colon != std::string::npos) {
      custom_strength = std::atof(kind.c_str() + colon + 1);
    }
    const int block = std::max(
        4, static_cast<int>((custom_strength > 0 ? custom_strength : 12.0) * scale));
    if (is_blur) {
      const int radius = std::max(
          4, static_cast<int>((custom_strength > 0 ? custom_strength : 10.0) * scale));
      // Sample surrounding context across the region boundary so edge text
      // stays soft without smearing into streaks or losing visual hierarchy.
      for (int pass = 0; pass < 2; ++pass) {
        const auto source = p.bgra;
        for (int y = y0; y < y1; ++y)
          for (int x = x0; x < x1; ++x) {
            int sums[3] = {0, 0, 0}, count = 0;
            for (int d = -radius; d <= radius; ++d) {
              int sx = (pass == 0) ? std::clamp(x + d, 0, p.width - 1) : x,
                  sy = (pass == 1) ? std::clamp(y + d, 0, p.height - 1) : y;
              auto i = (static_cast<size_t>(sy) * p.width + sx) * 4;
              for (int c = 0; c < 3; ++c)
                sums[c] += source[i + c];
              ++count;
            }
            auto i = (static_cast<size_t>(y) * p.width + x) * 4;
            for (int c = 0; c < 3; ++c)
              p.bgra[i + c] = static_cast<uint8_t>(sums[c] / count);
          }
      }
    } else {
      for (int y = y0; y < y1; y += block)
        for (int x = x0; x < x1; x += block) {
          int sums[3] = {0, 0, 0}, count = 0;
          for (int yy = y; yy < std::min(y + block, y1); ++yy)
            for (int xx = x; xx < std::min(x + block, x1); ++xx) {
              auto i = (static_cast<size_t>(yy) * p.width + xx) * 4;
              for (int c = 0; c < 3; ++c)
                sums[c] += p.bgra[i + c];
              ++count;
            }
          for (int yy = y; yy < std::min(y + block, y1); ++yy)
            for (int xx = x; xx < std::min(x + block, x1); ++xx) {
              auto i = (static_cast<size_t>(yy) * p.width + xx) * 4;
              for (int c = 0; c < 3; ++c)
                p.bgra[i + c] = static_cast<uint8_t>(sums[c] / count);
            }
        }
    }
  }
}
void Composite(Pixels &base, const Pixels &overlay) {
  if (base.width != overlay.width || base.height != overlay.height)
    throw std::runtime_error("Annotation dimensions differ");
  for (size_t i = 0; i < base.bgra.size(); i += 4) {
    int alpha = overlay.bgra[i + 3];
    for (int c = 0; c < 3; ++c)
      base.bgra[i + c] =
          static_cast<uint8_t>((overlay.bgra[i + c] * alpha +
                                base.bgra[i + c] * (255 - alpha) + 127) /
                               255);
    base.bgra[i + 3] = 255;
  }
}
static CLSID PngEncoder() {
  UINT count = 0, size = 0;
  Gdiplus::GetImageEncodersSize(&count, &size);
  std::vector<uint8_t> buffer(size);
  auto *encoders = reinterpret_cast<Gdiplus::ImageCodecInfo *>(buffer.data());
  Gdiplus::GetImageEncoders(count, size, encoders);
  for (UINT i = 0; i < count; ++i)
    if (wcscmp(encoders[i].MimeType, L"image/png") == 0)
      return encoders[i].Clsid;
  throw std::runtime_error("PNG encoder unavailable");
}
void SavePng(const Pixels &p, const std::wstring &path) {
  Gdiplus::Bitmap bitmap(p.width, p.height, p.width * 4, PixelFormat32bppARGB,
                         const_cast<uint8_t *>(p.bgra.data()));
  auto encoder = PngEncoder();
  if (bitmap.Save(path.c_str(), &encoder) != Gdiplus::Ok)
    throw std::runtime_error("PNG write failed");
}
std::vector<uint8_t> EncodePngBytes(const Pixels &p) {
  ComPtr<IStream> stream;
  Check(CreateStreamOnHGlobal(nullptr, TRUE, &stream));
  Gdiplus::Bitmap bitmap(p.width, p.height, p.width * 4, PixelFormat32bppARGB,
                         const_cast<uint8_t *>(p.bgra.data()));
  auto encoder = PngEncoder();
  if (bitmap.Save(stream.Get(), &encoder) != Gdiplus::Ok)
    throw std::runtime_error("PNG encode failed");
  HGLOBAL memory = nullptr;
  Check(GetHGlobalFromStream(stream.Get(), &memory));
  const SIZE_T size = GlobalSize(memory);
  auto *ptr = static_cast<uint8_t *>(GlobalLock(memory));
  if (!ptr)
    throw std::runtime_error("PNG encode failed");
  std::vector<uint8_t> bytes(ptr, ptr + size);
  GlobalUnlock(memory);
  return bytes;
}
static HGLOBAL CopyBytes(const void *data, size_t size) {
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, size);
  if (!memory)
    throw std::bad_alloc();
  auto *ptr = GlobalLock(memory);
  if (!ptr) {
    GlobalFree(memory);
    throw std::bad_alloc();
  }
  memcpy(ptr, data, size);
  GlobalUnlock(memory);
  return memory;
}
static bool PlaceClipboard(UINT format, HGLOBAL memory) {
  if (SetClipboardData(format, memory))
    return true;
  GlobalFree(memory);
  return false;
}
void CopyImage(const Pixels &p, HWND owner) {
  // Paint and many Win32 apps reject a lone top-down CF_DIBV5. Publish a
  // bottom-up BI_RGB CF_DIB first, then DIBV5 and PNG for modern consumers.
  auto dib = PackClipboardDib(p);
  auto dibv5 = PackClipboardDibV5(p);
  std::vector<uint8_t> png;
  try {
    png = EncodePngBytes(p);
  } catch (...) {
  }
  HGLOBAL dib_mem = CopyBytes(dib.data(), dib.size());
  HGLOBAL dibv5_mem = CopyBytes(dibv5.data(), dibv5.size());
  HGLOBAL png_mem = png.empty() ? nullptr : CopyBytes(png.data(), png.size());
  bool opened = false;
  for (int attempt = 0; attempt < 12 && !opened; ++attempt) {
    opened = OpenClipboard(owner) != FALSE;
    if (!opened)
      Sleep(10);
  }
  if (!opened) {
    GlobalFree(dib_mem);
    GlobalFree(dibv5_mem);
    if (png_mem)
      GlobalFree(png_mem);
    throw std::runtime_error("Clipboard is busy");
  }
  EmptyClipboard();
  const bool dib_ok = PlaceClipboard(CF_DIB, dib_mem);
  const bool dibv5_ok = PlaceClipboard(CF_DIBV5, dibv5_mem);
  UINT png_format = RegisterClipboardFormatW(L"PNG");
  bool png_ok = true;
  if (png_mem)
    png_ok = PlaceClipboard(png_format, png_mem);
  CloseClipboard();
  if (!dib_ok && !dibv5_ok && !png_ok)
    throw std::runtime_error("Clipboard write failed");
  if (!dib_ok)
    throw std::runtime_error("Clipboard write failed");
}
HICON LoadTrayIcon(HWND hwnd) {
  const UINT dpi = hwnd ? GetDpiForWindow(hwnd) : 96;
  const int cx = GetSystemMetricsForDpi(SM_CXSMICON, dpi);
  const int cy = GetSystemMetricsForDpi(SM_CYSMICON, dpi);
  HMODULE exe = GetModuleHandleW(nullptr);
  // Runner.rc stores the application icon as resource 101 (IDI_APP_ICON).
  if (HICON icon = static_cast<HICON>(LoadImageW(
          exe, MAKEINTRESOURCEW(101), IMAGE_ICON, cx, cy,
          LR_DEFAULTCOLOR | LR_SHARED)))
    return CopyIcon(icon);
  wchar_t path[MAX_PATH];
  if (GetModuleFileNameW(nullptr, path, MAX_PATH)) {
    HICON large_icon = nullptr, small_icon = nullptr;
    if (ExtractIconExW(path, 0, &large_icon, &small_icon, 1) > 0) {
      HICON copy = small_icon ? CopyIcon(small_icon)
                              : (large_icon ? CopyIcon(large_icon) : nullptr);
      if (large_icon)
        DestroyIcon(large_icon);
      if (small_icon)
        DestroyIcon(small_icon);
      if (copy)
        return copy;
    }
  }
  if (hwnd) {
    if (HICON icon = reinterpret_cast<HICON>(SendMessageW(hwnd, WM_GETICON,
                                                          ICON_SMALL, 0)))
      return CopyIcon(icon);
    if (HICON icon =
            reinterpret_cast<HICON>(GetClassLongPtrW(hwnd, GCLP_HICONSM)))
      return CopyIcon(icon);
    if (HICON icon = reinterpret_cast<HICON>(GetClassLongPtrW(hwnd, GCLP_HICON)))
      return CopyIcon(icon);
  }
  return nullptr;
}
HWND RootWindowAtPoint(POINT point, DWORD skip_pid) {
  struct State {
    POINT point;
    DWORD skip_pid;
    HWND found;
  } state{point, skip_pid, nullptr};
  EnumWindows(
      [](HWND window, LPARAM lp) -> BOOL {
        auto &s = *reinterpret_cast<State *>(lp);
        if (!IsWindowVisible(window) || IsIconic(window))
          return TRUE;
        DWORD pid = 0;
        GetWindowThreadProcessId(window, &pid);
        if (pid == s.skip_pid)
          return TRUE;
        DWORD cloaked = 0;
        DwmGetWindowAttribute(window, DWMWA_CLOAKED, &cloaked, sizeof(cloaked));
        if (cloaked)
          return TRUE;
        const LONG_PTR ex = GetWindowLongPtrW(window, GWL_EXSTYLE);
        if (ex & WS_EX_TOOLWINDOW)
          return TRUE;
        RECT bounds{};
        if (FAILED(DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS,
                                         &bounds, sizeof(bounds))))
          GetWindowRect(window, &bounds);
        if (PtInRect(&bounds, s.point)) {
          s.found = window;
          return FALSE;
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&state));
  return state.found;
}
void ParkScrollCursor(POINT screen_point, POINT *previous) {
  if (previous)
    GetCursorPos(previous);
  SetCursorPos(screen_point.x, screen_point.y);
}
void RestoreScrollCursor(POINT previous) {
  SetCursorPos(previous.x, previous.y);
}
bool SendScrollWheel(POINT screen_point, int delta) {
  // Keep the pointer over the selected point. SendInput is processed
  // asynchronously, so restoring the cursor immediately can deliver the wheel
  // to whatever sits under the old pointer position.
  SetCursorPos(screen_point.x, screen_point.y);
  INPUT input{};
  input.type = INPUT_MOUSE;
  input.mi.dwFlags = MOUSEEVENTF_WHEEL;
  input.mi.mouseData = static_cast<DWORD>(delta);
  return SendInput(1, &input, sizeof(INPUT)) == 1;
}
std::wstring TempFile(const std::wstring &ext) {
  wchar_t folder[MAX_PATH];
  GetTempPathW(MAX_PATH, folder);
  std::wstring root = std::wstring(folder) + L"Kacha";
  CreateDirectoryW(root.c_str(), nullptr);
  GUID id;
  CoCreateGuid(&id);
  wchar_t text[40];
  StringFromGUID2(id, text, 40);
  return root + L"\\" + text + L"." + ext;
}
std::wstring SaveDialog(HWND owner, const std::wstring &ext) {
  ComPtr<IFileSaveDialog> dialog;
  Check(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER,
                         IID_PPV_ARGS(&dialog)));
  std::wstring pattern = L"*." + ext;
  COMDLG_FILTERSPEC spec{pattern.c_str(), pattern.c_str()};
  dialog->SetFileTypes(1, &spec);
  dialog->SetDefaultExtension(ext.c_str());
  dialog->SetFileName((L"Kacha." + ext).c_str());
  HRESULT hr = dialog->Show(owner);
  if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED))
    return L"";
  Check(hr);
  ComPtr<IShellItem> item;
  Check(dialog->GetResult(&item));
  PWSTR path = nullptr;
  Check(item->GetDisplayName(SIGDN_FILESYSPATH, &path));
  std::wstring result(path);
  CoTaskMemFree(path);
  return result;
}
std::wstring FolderDialog(HWND owner) {
  ComPtr<IFileOpenDialog> dialog;
  Check(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER,
                         IID_PPV_ARGS(&dialog)));
  DWORD options;
  dialog->GetOptions(&options);
  dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM);
  HRESULT hr = dialog->Show(owner);
  if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED))
    return L"";
  Check(hr);
  ComPtr<IShellItem> item;
  Check(dialog->GetResult(&item));
  PWSTR path = nullptr;
  Check(item->GetDisplayName(SIGDN_FILESYSPATH, &path));
  std::wstring result(path);
  CoTaskMemFree(path);
  return result;
}
void PaintPixels(HDC dc, const RECT &r, const Pixels &p) {
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = p.width;
  info.bmiHeader.biHeight = -p.height;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  StretchDIBits(dc, r.left, r.top, r.right - r.left, r.bottom - r.top, 0, 0,
                p.width, p.height, p.bgra.data(), &info, DIB_RGB_COLORS,
                SRCCOPY);
}
std::vector<uint8_t> Rgba(const Pixels &p) {
  auto result = p.bgra;
  for (size_t i = 0; i < result.size(); i += 4) {
    std::swap(result[i], result[i + 2]);
    result[i + 3] = 255;
  }
  return result;
}
} // namespace native_capture_kit
