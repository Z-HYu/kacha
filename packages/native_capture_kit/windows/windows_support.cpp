#include "windows_support.h"
#include "windows_snapshot.h"
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <fstream>
#include <gdiplus.h>
#include <objbase.h>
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
  throw snapshot::DxgiError(DXGI_ERROR_NOT_FOUND);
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
void CopyImage(const Pixels &p, HWND owner) {
  const size_t size = sizeof(BITMAPV5HEADER) + p.bgra.size();
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, size);
  if (!memory)
    throw std::bad_alloc();
  auto *ptr = static_cast<uint8_t *>(GlobalLock(memory));
  BITMAPV5HEADER header{};
  header.bV5Size = sizeof(header);
  header.bV5Width = p.width;
  header.bV5Height = -p.height;
  header.bV5Planes = 1;
  header.bV5BitCount = 32;
  header.bV5Compression = BI_BITFIELDS;
  header.bV5RedMask = 0x00FF0000;
  header.bV5GreenMask = 0x0000FF00;
  header.bV5BlueMask = 0x000000FF;
  header.bV5AlphaMask = 0xFF000000;
  header.bV5CSType = LCS_sRGB;
  memcpy(ptr, &header, sizeof(header));
  memcpy(ptr + sizeof(header), p.bgra.data(), p.bgra.size());
  GlobalUnlock(memory);
  if (!OpenClipboard(owner)) {
    GlobalFree(memory);
    throw std::runtime_error("Clipboard is busy");
  }
  EmptyClipboard();
  if (!SetClipboardData(CF_DIBV5, memory)) {
    GlobalFree(memory);
    CloseClipboard();
    throw std::runtime_error("Clipboard write failed");
  }
  CloseClipboard();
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
