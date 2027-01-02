#include "native_capture_kit_plugin.h"
#include "windows_live.h"
#include "windows_support.h"
#include "../shared/ocr_text.h"
#include "../shared/scroll_pacer.h"
#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <dwmapi.h>
#include <flutter/texture_registrar.h>
#include <functional>
#include <gdiplus.h>
#include <map>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <shlobj.h>
#include <sstream>
#include <thread>
#include <wincred.h>
#include <windowsx.h>
#include <winrt/Windows.Data.Json.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>
namespace native_capture_kit {
using flutter::CustomEncodableValue;
using flutter::EncodableList;
using flutter::EncodableValue;
using winrt::Windows::Data::Json::JsonObject;
using winrt::Windows::Data::Json::JsonValue;
namespace {
constexpr UINT kTray = WM_APP + 81, kDispatch = WM_APP + 82;
constexpr UINT_PTR kTimer = 4981;
constexpr UINT_PTR kScrollTimer = 4982;
void Success() {}
void Ignore(const kacha::FlutterError &) {}
kacha::FlutterError Error(const std::exception &e) {
  return kacha::FlutterError("native-error", e.what());
}
kacha::FlutterError Error(const winrt::hresult_error &e) {
  return kacha::FlutterError("windows-error", winrt::to_string(e.message()));
}
std::string NewId() { return Utf8(TempFile(L"session")); }
std::wstring ReadSetting() {
  HKEY k;
  std::wstring data;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Kacha", 0, KEY_READ, &k) ==
      ERROR_SUCCESS) {
    DWORD n = 0;
    if (RegQueryValueExW(k, L"Preferences", nullptr, nullptr, nullptr, &n) ==
        ERROR_SUCCESS) {
      data.resize(n / sizeof(wchar_t));
      RegQueryValueExW(k, L"Preferences", nullptr, nullptr,
                       reinterpret_cast<BYTE *>(data.data()), &n);
      while (!data.empty() && data.back() == 0)
        data.pop_back();
    }
    RegCloseKey(k);
  }
  return data;
}
void WriteSetting(const std::wstring &value) {
  HKEY key;
  Check(HRESULT_FROM_WIN32(RegCreateKeyExW(HKEY_CURRENT_USER,
                                           L"Software\\Kacha", 0, nullptr, 0,
                                           KEY_WRITE, nullptr, &key, nullptr)));
  auto status =
      RegSetValueExW(key, L"Preferences", 0, REG_SZ,
                     reinterpret_cast<const BYTE *>(value.c_str()),
                     static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(key);
  Check(HRESULT_FROM_WIN32(status));
}
} // namespace
struct NativeCaptureKitPlugin::Impl {
  struct Frame {
    HMONITOR monitor = nullptr;
    RECT rect{};
    double scale = 1;
    std::string id;
    std::shared_ptr<Pixels> pixels;
    std::vector<uint8_t> rgba;
    FlutterDesktopPixelBuffer buffer{};
    std::unique_ptr<flutter::TextureVariant> texture;
    int64_t texture_id = -1;
    std::vector<uint8_t> preview_rgba;
    FlutterDesktopPixelBuffer preview_buffer{};
    std::unique_ptr<flutter::TextureVariant> preview_texture;
    int64_t preview_id = -1;
    EncodableList regions;
  };
  struct Visual {
    Impl *owner;
    std::shared_ptr<Pixels> pixels;
    std::string path;
    bool pin;
  };
  flutter::PluginRegistrarWindows *registrar;
  NativeCaptureKitPlugin *plugin;
  kacha::CaptureFlutterApi events;
  HWND hwnd, previous = nullptr;
  RECT old_rect{};
  LONG_PTR old_style = 0, old_ex = 0;
  std::map<std::string, std::unique_ptr<Frame>> frames;
  std::string session, active;
  std::vector<HWND> backgrounds, pins;
  bool locked = false, restore = false, overlay = false;
  int delegate = -1;
  ULONG_PTR gdiplus = 0;
  NOTIFYICONDATAW tray{};
  bool tray_icon_owned = false;
  std::string shortcut = "";
  int hotkey_id = 0;
  std::shared_ptr<WindowsLive> live;
  std::string live_mode;
  bool finishing_live = false;
  std::vector<HWND> live_windows;
  HWND live_label = nullptr;
  HWND scroll_target = nullptr, scroll_root = nullptr;
  POINT scroll_point{};
  POINT scroll_cursor{};
  bool scroll_cursor_parked = false;
  bool pins_concealed = false;
  RECT scroll_bounds{};
  int scroll_height = 0;
  bool scroll_mismatch = false;
  ScrollPacer scroll_pacer;
  double scroll_clock_origin = 0;
  std::chrono::steady_clock::time_point last_progress{};
  JsonObject preferences;
  std::vector<std::thread> workers;
  std::shared_ptr<std::atomic_bool> alive =
      std::make_shared<std::atomic_bool>(true);
  explicit Impl(flutter::PluginRegistrarWindows *r, NativeCaptureKitPlugin *p)
      : registrar(r), plugin(p), events(r->messenger()) {
    hwnd = GetAncestor(r->GetView()->GetNativeWindow(), GA_ROOT);
    Gdiplus::GdiplusStartupInput input;
    Gdiplus::GdiplusStartup(&gdiplus, &input, nullptr);
    auto saved = ReadSetting();
    if (!saved.empty()) {
      try {
        preferences = JsonObject::Parse(saved);
      } catch (...) {
      }
    }
    delegate = r->RegisterTopLevelWindowProcDelegate(
        [this](HWND window, UINT msg, WPARAM wp,
               LPARAM lp) -> std::optional<LRESULT> {
          return Message(window, msg, wp, lp);
        });
    tray.cbSize = sizeof(tray);
    tray.hWnd = hwnd;
    tray.uID = 1;
    tray.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    tray.uCallbackMessage = kTray;
    tray.hIcon = LoadTrayIcon(hwnd);
    tray_icon_owned = tray.hIcon != nullptr;
    wcscpy_s(tray.szTip, L"Kacha · 咔嚓");
    Shell_NotifyIconW(NIM_ADD, &tray);
    try {
      Shortcut(winrt::to_string(
          preferences.GetNamedString(L"shortcut", L"cmdShiftA")));
    } catch (...) {
      try {
        Shortcut("ctrlAltA");
      } catch (...) {
      }
    }
  }
  void RemoveTrayIcon() {
    if (tray.hWnd) {
      Shell_NotifyIconW(NIM_DELETE, &tray);
      tray.hWnd = nullptr;
    }
    if (tray_icon_owned && tray.hIcon) {
      DestroyIcon(tray.hIcon);
      tray_icon_owned = false;
    }
    tray.hIcon = nullptr;
  }
  void HideMainWindow() {
    ShowWindow(hwnd, SW_HIDE);
    LONG_PTR style = GetWindowLongPtr(hwnd, GWL_STYLE);
    if (style & WS_VISIBLE)
      SetWindowLongPtr(hwnd, GWL_STYLE, style & ~WS_VISIBLE);
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                     SWP_HIDEWINDOW);
  }
  void ShowMainWindow() {
    SetWindowDisplayAffinity(hwnd, WDA_NONE);
    ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
    SetForegroundWindow(hwnd);
  }
  void RequestQuit() {
    *alive = false;
    KillTimer(hwnd, kScrollTimer);
    KillTimer(hwnd, kTimer);
    RemoveTrayIcon();
    HideMainWindow();
    for (auto w : live_windows)
      if (IsWindow(w))
        ShowWindow(w, SW_HIDE);
    for (auto pin : pins)
      if (IsWindow(pin))
        ShowWindow(pin, SW_HIDE);
    if (live) {
      try {
        live->Finish(true);
      } catch (...) {
      }
    }
    PostQuitMessage(0);
  }
  ~Impl() {
    KillTimer(hwnd, kScrollTimer);
    *alive = false;
    if (live) {
      try {
        live->Finish(true);
      } catch (...) {
      }
    }
    for (auto w : live_windows)
      if (IsWindow(w))
        DestroyWindow(w);
    if (scroll_cursor_parked) {
      RestoreScrollCursor(scroll_cursor);
      scroll_cursor_parked = false;
    }
    for (auto &w : workers)
      if (w.joinable())
        w.join();
    Cleanup();
    for (auto pin : pins)
      if (IsWindow(pin))
        DestroyWindow(pin);
    if (hotkey_id)
      UnregisterHotKey(hwnd, hotkey_id);
    RemoveTrayIcon();
    registrar->UnregisterTopLevelWindowProcDelegate(delegate);
    Gdiplus::GdiplusShutdown(gdiplus);
  }
  void Dispatch(std::function<void()> callback) {
    auto *cb = new std::function<void()>(std::move(callback));
    if (!PostMessage(hwnd, kDispatch, 0, reinterpret_cast<LPARAM>(cb)))
      delete cb;
  }
  void Notice(const std::wstring &) {}
  void Shortcut(const std::string &name) {
    std::string normalized = name;
    if (name == "cmdShiftA")
      normalized = "ctrl+shift+A";
    else if (name == "ctrlAltA")
      normalized = "ctrl+alt+A";
    else if (name == "cmdShiftX")
      normalized = "ctrl+shift+X";

    std::vector<std::string> parts;
    std::stringstream ss(normalized);
    std::string token;
    while (std::getline(ss, token, '+')) {
      if (!token.empty())
        parts.push_back(token);
    }
    if (parts.empty())
      throw std::runtime_error("不支持的快捷键组合。");

    std::string key_upper = parts.back();
    std::transform(key_upper.begin(), key_upper.end(), key_upper.begin(),
                   [](unsigned char c) { return static_cast<char>(std::toupper(c)); });
    UINT vk = 0;
    std::string key_label = key_upper;
    bool is_fn = false;
    if (key_upper.size() == 1 &&
        ((key_upper[0] >= 'A' && key_upper[0] <= 'Z') ||
         (key_upper[0] >= '0' && key_upper[0] <= '9'))) {
      vk = static_cast<UINT>(key_upper[0]);
    } else if (key_upper.size() >= 2 && key_upper[0] == 'F') {
      int n = std::atoi(key_upper.c_str() + 1);
      if (n >= 1 && n <= 12) {
        vk = VK_F1 + static_cast<UINT>(n - 1);
        is_fn = true;
      }
    } else if (key_upper == "SPACE") {
      vk = VK_SPACE;
      key_label = "Space";
    } else if (key_upper == "MINUS") {
      vk = VK_OEM_MINUS;
      key_label = "-";
    } else if (key_upper == "EQUAL") {
      vk = VK_OEM_PLUS;
      key_label = "=";
    } else if (key_upper == "BRACKETLEFT") {
      vk = VK_OEM_4;
      key_label = "[";
    } else if (key_upper == "BRACKETRIGHT") {
      vk = VK_OEM_6;
      key_label = "]";
    } else if (key_upper == "SEMICOLON") {
      vk = VK_OEM_1;
      key_label = ";";
    } else if (key_upper == "QUOTE") {
      vk = VK_OEM_7;
      key_label = "'";
    } else if (key_upper == "COMMA") {
      vk = VK_OEM_COMMA;
      key_label = ",";
    } else if (key_upper == "PERIOD") {
      vk = VK_OEM_PERIOD;
      key_label = ".";
    } else if (key_upper == "SLASH") {
      vk = VK_OEM_2;
      key_label = "/";
    } else if (key_upper == "BACKQUOTE") {
      vk = VK_OEM_3;
      key_label = "`";
    } else if (key_upper == "BACKSLASH") {
      vk = VK_OEM_5;
      key_label = "\\";
    }
    if (vk == 0)
      throw std::runtime_error("不支持的快捷键按键。");

    UINT mods = MOD_NOREPEAT;
    bool has_primary = false;
    for (size_t idx = 0; idx + 1 < parts.size(); ++idx) {
      std::string m = parts[idx];
      std::transform(m.begin(), m.end(), m.begin(),
                     [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
      if (m == "ctrl" || m == "control") {
        mods |= MOD_CONTROL;
        has_primary = true;
      } else if (m == "alt" || m == "opt" || m == "option") {
        mods |= MOD_ALT;
        has_primary = true;
      } else if (m == "cmd" || m == "meta" || m == "win") {
        mods |= MOD_WIN;
        has_primary = true;
      } else if (m == "shift") {
        mods |= MOD_SHIFT;
      } else {
        throw std::runtime_error("不支持的修饰键。");
      }
    }
    if (!has_primary && !is_fn)
      throw std::runtime_error("快捷键需包含 Ctrl / Alt / Win 或使用 F1–F12。");

    std::string label;
    auto append = [&](const std::string &part) {
      if (!label.empty())
        label += " + ";
      label += part;
    };
    if (mods & MOD_CONTROL) append("Ctrl");
    if (mods & MOD_ALT) append("Alt");
    if (mods & MOD_SHIFT) append("Shift");
    if (mods & MOD_WIN) append("Win");
    append(key_label);

    if (shortcut == label) {
      preferences.Insert(L"shortcut",
                         JsonValue::CreateStringValue(winrt::to_hstring(name)));
      return;
    }
    int next = hotkey_id == 821 ? 822 : 821;
    if (!RegisterHotKey(hwnd, next, mods, vk))
      throw std::runtime_error("该快捷键已被其他应用占用，原快捷键保持有效。");
    if (hotkey_id)
      UnregisterHotKey(hwnd, hotkey_id);
    hotkey_id = next;
    shortcut = label;
    preferences.Insert(L"shortcut",
                       JsonValue::CreateStringValue(winrt::to_hstring(name)));
  }
  std::optional<LRESULT> Message(HWND window, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_TIMER && wp == kScrollTimer) {
      ScrollTick();
      return 0;
    }
    if (msg == kDispatch) {
      std::unique_ptr<std::function<void()>> cb(
          reinterpret_cast<std::function<void()> *>(lp));
      (*cb)();
      return 0;
    }
    if (msg == WM_HOTKEY && static_cast<int>(wp) == hotkey_id) {
      if (live) {
        plugin->FinishLiveCapture(false, [](auto) {});
      } else if (session.empty()) {
        events.OnGlobalHotkeyTriggered(Success, Ignore);
      }
      return 0;
    }
    if (msg == WM_CLOSE) {
      if (!session.empty()) {
        restore = false;
        Cleanup();
        events.OnCaptureInterrupted("截图已取消", Success, Ignore);
      }
      // Hide the actual window that received Close, including its title bar.
      ShowWindow(window, SW_HIDE);
      return 0;
    }
    if (msg == WM_DISPLAYCHANGE && live) {
      plugin->FinishLiveCapture(true, [](auto) {});
      events.OnCaptureInterrupted("显示器配置已改变，录制已取消。", Success,
                                  Ignore);
      return 0;
    }
    if (msg == WM_DISPLAYCHANGE && !session.empty()) {
      Cleanup();
      events.OnCaptureInterrupted("显示器配置已改变，请重新截图。", Success,
                                  Ignore);
      return 0;
    }
    if (msg == WM_TIMER && wp == kTimer && !locked) {
      POINT pt;
      GetCursorPos(&pt);
      for (const auto &pair : frames) {
        const auto &f = *pair.second;
        if (f.id != active && PtInRect(&f.rect, pt)) {
          active = f.id;
          Move();
          events.OnActiveDisplayChanged(active, Success, Ignore);
          break;
        }
      }
      return 0;
    }
    if (msg == kTray && (lp == WM_RBUTTONUP || lp == WM_LBUTTONUP)) {
      HMENU menu = CreatePopupMenu();
      AppendMenuW(menu, MF_STRING, 1, L"截取屏幕");
      AppendMenuW(menu, MF_STRING, 2, L"打开 Kacha");
      AppendMenuW(menu, MF_STRING, 3, L"退出 Kacha");
      POINT pt;
      GetCursorPos(&pt);
      SetForegroundWindow(hwnd);
      int choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x,
                                  pt.y, 0, hwnd, nullptr);
      DestroyMenu(menu);
      if (choice == 1 && session.empty() && !live)
        events.OnGlobalHotkeyTriggered(Success, Ignore);
      if (choice == 2) {
        ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
        SetForegroundWindow(hwnd);
      }
      if (choice == 3)
        RequestQuit();
      return 0;
    }
    return std::nullopt;
  }
  void ScrollTick() {
    if (!live || finishing_live) {
      KillTimer(hwnd, kScrollTimer);
      return;
    }
    auto stop = [this](const wchar_t *reason) {
      KillTimer(hwnd, kScrollTimer);
      SetWindowTextW(live_label, reason);
      plugin->FinishLiveCapture(false, [](auto) {});
    };
    HWND front = GetForegroundWindow();
    DWORD pid = 0;
    GetWindowThreadProcessId(front, &pid);
    RECT current_bounds{};
    HWND hit = RootWindowAtPoint(scroll_point, GetCurrentProcessId());
    if (!IsWindow(scroll_root) ||
        !GetWindowRect(scroll_root, &current_bounds) ||
        !EqualRect(&current_bounds, &scroll_bounds) ||
        (hit && hit != scroll_root)) {
      stop(L"目标窗口已改变，停止自动滚动");
      return;
    }
    if (pid == GetCurrentProcessId()) {
      SetForegroundWindow(scroll_root);
    } else if (front != scroll_root &&
               GetAncestor(front, GA_ROOT) != scroll_root) {
      stop(L"目标窗口已改变，停止自动滚动");
      return;
    }
    const double now =
        std::chrono::duration<double>(std::chrono::steady_clock::now()
                                          .time_since_epoch())
            .count() -
        scroll_clock_origin;
    scroll_pacer.Observe(scroll_height, scroll_mismatch, now);
    const auto action = scroll_pacer.Next(now);
    if (action.kind == ScrollPacer::Kind::wait)
      return;
    if (action.kind == ScrollPacer::Kind::stop) {
      stop(Wide(action.reason).c_str());
      return;
    }
    // Chrome ignores posted WM_MOUSEWHEEL, so deliver a real wheel event at
    // the selected point. Leave the cursor parked until scrolling finishes.
    SetForegroundWindow(scroll_root);
    if (!SendScrollWheel(scroll_point, -WHEEL_DELTA) &&
        !PostMessage(scroll_target ? scroll_target : scroll_root, WM_MOUSEWHEEL,
                     MAKEWPARAM(0, -WHEEL_DELTA),
                     MAKELPARAM(scroll_point.x, scroll_point.y)))
      stop(L"目标应用拒绝滚动，已停止");
  }
  static LRESULT CALLBACK VisualProc(HWND window, UINT msg, WPARAM wp,
                                     LPARAM lp) {
    auto *v =
        reinterpret_cast<Visual *>(GetWindowLongPtr(window, GWLP_USERDATA));
    if (msg == WM_NCCREATE) {
      v = static_cast<Visual *>(
          reinterpret_cast<CREATESTRUCT *>(lp)->lpCreateParams);
      SetWindowLongPtr(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(v));
    }
    if (v && msg == WM_PAINT) {
      PAINTSTRUCT ps;
      HDC dc = BeginPaint(window, &ps);
      RECT rect;
      GetClientRect(window, &rect);
      PaintPixels(dc, rect, *v->pixels);
      EndPaint(window, &ps);
      return 0;
    }
    if (v && v->pin && msg == WM_NCHITTEST)
      return HTCAPTION;
    if (v && v->pin && (msg == WM_CONTEXTMENU || msg == WM_NCRBUTTONUP)) {
      HMENU menu = CreatePopupMenu();
      AppendMenuW(menu, MF_STRING, 1, L"复制图片");
      AppendMenuW(menu, MF_STRING, 2, L"提取文字");
      AppendMenuW(menu, MF_STRING, 3, L"重新标注");
      AppendMenuW(menu, MF_STRING, 4, L"询问 AI");
      AppendMenuW(menu, MF_STRING, 5, L"关闭贴图");
      POINT pt;
      GetCursorPos(&pt);
      SetForegroundWindow(window);
      int choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x,
                                  pt.y, 0, window, nullptr);
      DestroyMenu(menu);
      try {
        if (choice == 1)
          CopyImage(*v->pixels, window);
        if (choice >= 2 && choice <= 4) {
          ShowWindow(v->owner->hwnd, SW_SHOW);
          SetForegroundWindow(v->owner->hwnd);
          v->owner->events.OnPinAction(v->path,
                                       choice == 2   ? "ocr"
                                       : choice == 3 ? "edit"
                                                     : "ai",
                                       Success, Ignore);
        }
        if (choice == 5)
          DestroyWindow(window);
      } catch (const std::exception &e) {
        v->owner->Notice(Wide(e.what()));
      }
      return 0;
    }
    if (msg == WM_NCDESTROY) {
      delete v;
      SetWindowLongPtr(window, GWLP_USERDATA, 0);
    }
    return DefWindowProc(window, msg, wp, lp);
  }
  HWND VisualWindow(std::shared_ptr<Pixels> image, const RECT &rect, bool pin,
                    const std::string &path = "") {
    WNDCLASSW cls{};
    cls.lpfnWndProc = VisualProc;
    cls.hInstance = GetModuleHandle(nullptr);
    cls.lpszClassName = L"KachaPixelWindow";
    cls.hCursor = LoadCursor(nullptr, IDC_ARROW);
    RegisterClassW(&cls);
    auto *visual = new Visual{this, image, path, pin};
    HWND window = CreateWindowExW(
        WS_EX_TOPMOST | WS_EX_TOOLWINDOW |
            (pin ? 0 : WS_EX_TRANSPARENT | WS_EX_NOACTIVATE),
        cls.lpszClassName, L"Kacha · 贴图", WS_POPUP, rect.left, rect.top,
        rect.right - rect.left, rect.bottom - rect.top, nullptr, nullptr,
        cls.hInstance, visual);
    if (!window) {
      delete visual;
      throw std::runtime_error("Cannot create capture window");
    }
    ShowWindow(window, SW_SHOWNOACTIVATE);
    return window;
  }
  static LRESULT CALLBACK LiveProc(HWND w, UINT msg, WPARAM wp, LPARAM lp) {
    auto *i = reinterpret_cast<Impl *>(GetWindowLongPtr(w, GWLP_USERDATA));
    if (msg == WM_NCCREATE) {
      i = static_cast<Impl *>(
          reinterpret_cast<CREATESTRUCT *>(lp)->lpCreateParams);
      SetWindowLongPtr(w, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(i));
    }
    if (msg == WM_ERASEBKGND) {
      RECT bounds;
      GetClientRect(w, &bounds);
      auto dc = reinterpret_cast<HDC>(wp);
      SetDCBrushColor(dc, RGB(32, 41, 35));
      FillRect(dc, &bounds, reinterpret_cast<HBRUSH>(GetStockObject(DC_BRUSH)));
      return 1;
    }
    if (msg == WM_CTLCOLORSTATIC) {
      auto dc = reinterpret_cast<HDC>(wp);
      SetTextColor(dc, RGB(255, 255, 255));
      SetBkColor(dc, RGB(32, 41, 35));
      SetDCBrushColor(dc, RGB(32, 41, 35));
      return reinterpret_cast<LRESULT>(GetStockObject(DC_BRUSH));
    }
    if (msg == WM_DRAWITEM && (wp == 1 || wp == 2)) {
      const auto *item = reinterpret_cast<DRAWITEMSTRUCT *>(lp);
      const int saved = SaveDC(item->hDC);
      SetDCBrushColor(item->hDC, RGB(32, 41, 35));
      FillRect(item->hDC, &item->rcItem, reinterpret_cast<HBRUSH>(GetStockObject(DC_BRUSH)));
      const bool pressed = (item->itemState & ODS_SELECTED) != 0;
      SetDCBrushColor(item->hDC, wp == 1 ? RGB(39, 123, 98) : RGB(44, 58, 49));
      SetDCPenColor(item->hDC, RGB(64, 80, 71));
      SelectObject(item->hDC, GetStockObject(DC_BRUSH));
      SelectObject(item->hDC, GetStockObject(DC_PEN));
      RoundRect(item->hDC, item->rcItem.left, item->rcItem.top,
                item->rcItem.right, item->rcItem.bottom, 13, 13);
      SetBkMode(item->hDC, TRANSPARENT);
      SetTextColor(item->hDC, (item->itemState & ODS_DISABLED) ? RGB(120, 134, 124) : RGB(255, 255, 255));
      SelectObject(item->hDC, GetStockObject(DEFAULT_GUI_FONT));
      RECT text = item->rcItem;
      if (pressed) OffsetRect(&text, 1, 1);
      DrawTextW(item->hDC, wp == 1 ? L"完成保存" : L"取消", -1, &text,
                DT_CENTER | DT_VCENTER | DT_SINGLELINE);
      if (item->itemState & ODS_FOCUS) {
        InflateRect(&text, -4, -4);
        DrawFocusRect(item->hDC, &text);
      }
      RestoreDC(item->hDC, saved);
      return TRUE;
    }
    if (i && msg == WM_COMMAND && (LOWORD(wp) == 1 || LOWORD(wp) == 2)) {
      i->plugin->FinishLiveCapture(LOWORD(wp) == 2, [](auto) {});
      return 0;
    }
    if (i && msg == WM_CLOSE) {
      i->plugin->FinishLiveCapture(true, [](auto) {});
      return 0;
    }
    return DefWindowProc(w, msg, wp, lp);
  }
  void LiveControls(const RECT &rect) {
    auto green = std::make_shared<Pixels>();
    green->width = 1;
    green->height = 1;
    green->bgra = {183, 225, 138, 255};
    for (const RECT &r : std::vector<RECT>{
             {rect.left - 2, rect.top - 2, rect.right + 2, rect.top},
             {rect.left - 2, rect.bottom, rect.right + 2, rect.bottom + 2},
             {rect.left - 2, rect.top, rect.left, rect.bottom},
             {rect.right, rect.top, rect.right + 2, rect.bottom}}) {
      auto w = VisualWindow(green, r, false);
      SetWindowDisplayAffinity(w, WDA_EXCLUDEFROMCAPTURE);
      live_windows.push_back(w);
    }
    WNDCLASSW cls{};
    cls.lpfnWndProc = LiveProc;
    cls.hInstance = GetModuleHandle(nullptr);
    cls.lpszClassName = L"KachaLiveControl";
    cls.hbrBackground = nullptr;
    cls.hCursor = LoadCursor(nullptr, IDC_ARROW);
    RegisterClassW(&cls);
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    GetMonitorInfo(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST), &info);
    int x = std::clamp(static_cast<int>(rect.left),
                       static_cast<int>(info.rcWork.left),
                       static_cast<int>(info.rcWork.right) - 560),
        y = std::min(static_cast<int>(rect.bottom) + 8,
                     static_cast<int>(info.rcWork.bottom) - 100);
    HWND control = CreateWindowExW(
        WS_EX_TOPMOST | WS_EX_TOOLWINDOW, cls.lpszClassName,
        L"Kacha · 采集控制", WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, x, y, 560,
        100, nullptr, nullptr, cls.hInstance, this);
    BOOL dark = TRUE;
    DwmSetWindowAttribute(control, 20, &dark, sizeof(dark));
    SetWindowDisplayAffinity(control, WDA_EXCLUDEFROMCAPTURE);
    live_label =
        CreateWindowW(L"STATIC", L"采集中", WS_CHILD | WS_VISIBLE, 10, 10, 330,
                      40, control, nullptr, cls.hInstance, nullptr);
    CreateWindowW(L"BUTTON", L"完成保存", WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_OWNERDRAW, 350, 12, 100,
                  30, control, reinterpret_cast<HMENU>(1), cls.hInstance,
                  nullptr);
    CreateWindowW(L"BUTTON", L"取消", WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_OWNERDRAW, 460, 12, 70, 30,
                  control, reinterpret_cast<HMENU>(2), cls.hInstance, nullptr);
    ShowWindow(control, SW_SHOWNOACTIVATE);
    live_windows.push_back(control);
  }
  void SetPinsConcealed(bool concealed) {
    pins_concealed = concealed;
    for (auto pin : pins) {
      if (!IsWindow(pin))
        continue;
      SetWindowDisplayAffinity(pin, concealed ? WDA_EXCLUDEFROMCAPTURE
                                              : WDA_NONE);
      ShowWindow(pin, concealed ? SW_HIDE : SW_SHOWNOACTIVATE);
    }
  }
  void CloseLiveControls() {
    KillTimer(hwnd, kScrollTimer);
    scroll_target = nullptr;
    if (scroll_cursor_parked) {
      RestoreScrollCursor(scroll_cursor);
      scroll_cursor_parked = false;
    }
    if (pins_concealed)
      SetPinsConcealed(false);
    for (auto w : live_windows)
      if (IsWindow(w))
        DestroyWindow(w);
    live_windows.clear();
    live_label = nullptr;
  }
  void Register(Frame &f) {
    f.rgba = Rgba(*f.pixels);
    f.buffer.buffer = f.rgba.data();
    f.buffer.width = f.pixels->width;
    f.buffer.height = f.pixels->height;
    f.texture =
        std::make_unique<flutter::TextureVariant>(flutter::PixelBufferTexture(
            [&f](size_t, size_t) { return &f.buffer; }));
    f.texture_id =
        registrar->texture_registrar()->RegisterTexture(f.texture.get());
    registrar->texture_registrar()->MarkTextureFrameAvailable(f.texture_id);
  }
  kacha::DisplaySnapshot Describe(const Frame &f) {
    kacha::DisplaySnapshot d(f.id, f.texture_id, f.rect.left / f.scale,
                             f.rect.top / f.scale, f.pixels->width / f.scale,
                             f.pixels->height / f.scale, f.scale);
    d.set_regions(f.regions);
    return d;
  }
  Frame &Get(const std::string &sid, const std::string &id) {
    if (sid != session || frames.count(id) == 0)
      throw std::runtime_error("截图会话已结束。");
    return *frames.at(id);
  }
  void Move() {
    const auto &r = frames.at(active)->rect;
    SetWindowPos(hwnd, HWND_TOPMOST, r.left, r.top, r.right - r.left,
                 r.bottom - r.top, SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  }
  void Cleanup() {
    KillTimer(hwnd, kTimer);
    ShowWindow(hwnd, SW_HIDE);
    for (auto w : backgrounds)
      DestroyWindow(w);
    backgrounds.clear();
    if (overlay) {
      // Restoring old_style can reintroduce WS_VISIBLE and flash the workspace
      // over the capture region. Keep the frame hidden unless we are returning
      // to the editor/workspace.
      LONG_PTR style = restore ? old_style : (old_style & ~WS_VISIBLE);
      SetWindowLongPtr(hwnd, GWL_STYLE, style);
      SetWindowLongPtr(hwnd, GWL_EXSTYLE, old_ex);
      SetWindowPos(hwnd, HWND_NOTOPMOST, old_rect.left, old_rect.top,
                   old_rect.right - old_rect.left,
                   old_rect.bottom - old_rect.top,
                   SWP_FRAMECHANGED | SWP_NOACTIVATE |
                       (restore ? SWP_SHOWWINDOW : SWP_HIDEWINDOW));
      if (restore) {
        ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
        SetForegroundWindow(hwnd);
      } else {
        HideMainWindow();
        if (IsWindow(previous))
          SetForegroundWindow(previous);
      }
    }
    for (const auto &pair : frames) {
      auto &f = *pair.second;
      if (f.texture_id >= 0)
        registrar->texture_registrar()->UnregisterTexture(f.texture_id);
      if (f.preview_id >= 0)
        registrar->texture_registrar()->UnregisterTexture(f.preview_id);
    }
    frames.clear();
    session.clear();
    active.clear();
    overlay = false;
    locked = false;
  }
  void Windows(Frame &f) {
    struct Data {
      Frame *f;
      DWORD pid;
    };
    Data data{&f, GetCurrentProcessId()};
    EnumWindows(
        [](HWND w, LPARAM lp) -> BOOL {
          auto &d = *reinterpret_cast<Data *>(lp);
          DWORD pid;
          GetWindowThreadProcessId(w, &pid);
          if (pid == d.pid || !IsWindowVisible(w) || IsIconic(w))
            return TRUE;
          DWORD cloaked = 0;
          DwmGetWindowAttribute(w, DWMWA_CLOAKED, &cloaked, sizeof(cloaked));
          if (cloaked)
            return TRUE;
          RECT r;
          if (FAILED(DwmGetWindowAttribute(w, DWMWA_EXTENDED_FRAME_BOUNDS, &r,
                                           sizeof(r))))
            GetWindowRect(w, &r);
          RECT clipped;
          if (IntersectRect(&clipped, &r, &d.f->rect) &&
              clipped.right - clipped.left > 30 &&
              clipped.bottom - clipped.top > 20) {
            auto &f = *d.f;
            kacha::CaptureRegion region(
                (clipped.left - f.rect.left) / f.scale,
                (clipped.top - f.rect.top) / f.scale,
                (clipped.right - clipped.left) / f.scale,
                (clipped.bottom - clipped.top) / f.scale, "window");
            f.regions.emplace_back(CustomEncodableValue(region));
          }
          return TRUE;
        },
        reinterpret_cast<LPARAM>(&data));
  }
};
void NativeCaptureKitPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows *r) {
  auto plugin = std::make_unique<NativeCaptureKitPlugin>(r);
  kacha::CaptureHostApi::SetUp(r->messenger(), plugin.get());
  r->AddPlugin(std::move(plugin));
}
NativeCaptureKitPlugin::NativeCaptureKitPlugin(
    flutter::PluginRegistrarWindows *r)
    : impl_(std::make_unique<Impl>(r, this)) {}
NativeCaptureKitPlugin::~NativeCaptureKitPlugin() {
  kacha::CaptureHostApi::SetUp(impl_->registrar->messenger(), nullptr);
}
kacha::ErrorOr<kacha::CaptureCapabilities>
NativeCaptureKitPlugin::Capabilities() {
  kacha::CaptureCapabilities caps(true, true, true);
  caps.set_capture_shortcut(impl_->shortcut);
  caps.set_settings(true);
  caps.set_live_capture(true);
  return caps;
}
kacha::ErrorOr<kacha::CapturePermission>
NativeCaptureKitPlugin::CheckScreenCapturePermission() {
  return kacha::CapturePermission::kGranted;
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::OpenScreenCaptureSettings() {
  return std::nullopt;
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::ShowPermissionDragHelper(const std::string &) {
  return std::nullopt;
}
std::optional<kacha::FlutterError> NativeCaptureKitPlugin::RevealCurrentApp() {
  wchar_t executable[32768];
  if (GetModuleFileNameW(nullptr, executable, 32768)) {
    std::wstring args = L"/select,\"" + std::wstring(executable) + L"\"";
    ShellExecuteW(nullptr, L"open", L"explorer.exe", args.c_str(), nullptr,
                  SW_SHOWNORMAL);
  }
  return std::nullopt;
}
void NativeCaptureKitPlugin::StartCaptureSession(
    bool from_hotkey,
    std::function<void(kacha::ErrorOr<kacha::CaptureSession>)> result) {
  auto &i = *impl_;
  try {
    if (!i.session.empty())
      throw std::runtime_error("已有截图正在进行。");
    i.restore = !from_hotkey && IsWindowVisible(i.hwnd);
    i.previous = GetForegroundWindow();
    GetWindowRect(i.hwnd, &i.old_rect);
    i.old_style = GetWindowLongPtr(i.hwnd, GWL_STYLE);
    i.old_ex = GetWindowLongPtr(i.hwnd, GWL_EXSTYLE);
    i.overlay = true;
    ShowWindow(i.hwnd, SW_HIDE);
    DwmFlush();
    std::vector<HMONITOR> monitors;
    EnumDisplayMonitors(
        nullptr, nullptr,
        [](HMONITOR m, HDC, LPRECT, LPARAM p) -> BOOL {
          reinterpret_cast<std::vector<HMONITOR> *>(p)->push_back(m);
          return TRUE;
        },
        reinterpret_cast<LPARAM>(&monitors));
    POINT cursor{};
    GetCursorPos(&cursor);
    EncodableList displays;
    for (auto monitor : monitors) {
      auto f = std::make_unique<Impl::Frame>();
      f->monitor = monitor;
      MONITORINFO info{};
      info.cbSize = sizeof(info);
      if (!GetMonitorInfo(monitor, &info))
        throw std::runtime_error("显示器配置已改变，请重新截图。");
      f->rect = info.rcMonitor;
      UINT x = 96, y = 96;
      GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &x, &y);
      f->scale = x / 96.0;
      f->id = std::to_string(reinterpret_cast<uintptr_t>(monitor));
      f->pixels = std::make_shared<Pixels>(CaptureMonitor(monitor, f->rect));
      for (size_t a = 3; a < f->pixels->bgra.size(); a += 4)
        f->pixels->bgra[a] = 255;
      i.Windows(*f);
      i.Register(*f);
      if (PtInRect(&f->rect, cursor))
        i.active = f->id;
      displays.emplace_back(CustomEncodableValue(i.Describe(*f)));
      i.frames[f->id] = std::move(f);
    }
    if (i.frames.empty())
      throw std::runtime_error("没有可用显示器。");
    if (i.active.empty())
      i.active = i.frames.begin()->first;
    i.session = NewId();
    for (auto &pair : i.frames)
      i.backgrounds.push_back(
          i.VisualWindow(pair.second->pixels, pair.second->rect, false));
    SetWindowLongPtr(i.hwnd, GWL_STYLE, WS_POPUP | WS_VISIBLE);
    SetWindowLongPtr(i.hwnd, GWL_EXSTYLE, WS_EX_TOOLWINDOW);
    i.Move();
    SetForegroundWindow(i.hwnd);
    SetTimer(i.hwnd, kTimer, 40, nullptr);
    result(kacha::CaptureSession(i.session, i.active, displays));
  } catch (const std::exception &e) {
    // A failed background capture must not leave the error in a hidden window.
    if (from_hotkey && i.overlay)
      i.restore = true;
    i.Cleanup();
    result(Error(e));
  }
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::EndCaptureSession(const std::string &sid) {
  if (sid == impl_->session)
    impl_->Cleanup();
  return std::nullopt;
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::SetSelectionLocked(bool locked) {
  impl_->locked = locked;
  return std::nullopt;
}
void NativeCaptureKitPlugin::DetectCaptureRegions(
    const std::string &sid, const std::string &id,
    std::function<void(kacha::ErrorOr<EncodableList>)> result) {
  try {
    auto &f = impl_->Get(sid, id);
    auto pixels = f.pixels;
    auto regions = f.regions;
    double scale = f.scale;
    auto *i = impl_.get();
    auto alive = i->alive;
    i->workers.emplace_back([i, alive, pixels, regions, scale, sid, id,
                             result]() mutable {
      for (const auto &r : DetectRectangles(*pixels)) {
        kacha::CaptureRegion region(r.x / scale, r.y / scale, r.width / scale,
                                    r.height / scale, "rectangle");
        regions.emplace_back(CustomEncodableValue(region));
      }
      auto path = TempFile(L"png");
      try {
        winrt::init_apartment(winrt::apartment_type::multi_threaded);
        SavePng(*pixels, path);
        using namespace winrt::Windows;
        auto file = Storage::StorageFile::GetFileFromPathAsync(path).get();
        auto stream = file.OpenAsync(Storage::FileAccessMode::Read).get();
        auto decoder =
            Graphics::Imaging::BitmapDecoder::CreateAsync(stream).get();
        double ratio =
            std::min(1.0, 2048.0 / std::max(pixels->width, pixels->height));
        Graphics::Imaging::BitmapTransform transform;
        transform.ScaledWidth(static_cast<uint32_t>(pixels->width * ratio));
        transform.ScaledHeight(static_cast<uint32_t>(pixels->height * ratio));
        auto bitmap =
            decoder
                .GetSoftwareBitmapAsync(
                    Graphics::Imaging::BitmapPixelFormat::Bgra8,
                    Graphics::Imaging::BitmapAlphaMode::Premultiplied,
                    transform,
                    Graphics::Imaging::ExifOrientationMode::
                        IgnoreExifOrientation,
                    Graphics::Imaging::ColorManagementMode::DoNotColorManage)
                .get();
        auto engine =
            Media::Ocr::OcrEngine::TryCreateFromUserProfileLanguages();
        if (engine) {
          auto recognized = engine.RecognizeAsync(bitmap).get();
          int count = 0;
          for (const auto &line : recognized.Lines()) {
            double left = 1e9, top = 1e9, right = 0, bottom = 0;
            for (const auto &word : line.Words()) {
              auto r = word.BoundingRect();
              left = std::min(left, static_cast<double>(r.X));
              top = std::min(top, static_cast<double>(r.Y));
              right = std::max(right, static_cast<double>(r.X + r.Width));
              bottom = std::max(bottom, static_cast<double>(r.Y + r.Height));
            }
            if (right > left && bottom > top) {
              double s = ratio * scale;
              kacha::CaptureRegion region(
                  std::max(0.0, left / s - 3), std::max(0.0, top / s - 3),
                  (right - left) / s + 6, (bottom - top) / s + 6, "text");
              regions.emplace_back(CustomEncodableValue(region));
            }
            if (++count >= 120)
              break;
          }
        }
      } catch (...) {
      }
      DeleteFileW(path.c_str());
      if (*alive)
        i->Dispatch([i, alive, sid, id, regions, result] {
          if (!*alive)
            return;
          if (i->session != sid || i->frames.count(id) == 0) {
            result(kacha::FlutterError("expired-session", "截图会话已结束。"));
            return;
          }
          result(regions);
        });
    });
  } catch (const std::exception &e) {
    result(Error(e));
  }
}

kacha::ErrorOr<kacha::PixelPatch>
NativeCaptureKitPlugin::SamplePixelPatch(const std::string &sid,
                                         const std::string &id, double x,
                                         double y, int64_t radius) {
  try {
    auto &f = impl_->Get(sid, id);
    if (!std::isfinite(x) || !std::isfinite(y) || radius < 0 || radius > 16)
      throw std::runtime_error("无效取色坐标。");
    const auto &p = *f.pixels;
    int px = std::clamp(static_cast<int>(x * f.scale), 0, p.width - 1),
        py = std::clamp(static_cast<int>(y * f.scale), 0, p.height - 1),
        r = static_cast<int>(radius);
    std::vector<uint8_t> rgba;
    for (int dy = -r; dy <= r; ++dy)
      for (int dx = -r; dx <= r; ++dx) {
        auto offset =
            (static_cast<size_t>(std::clamp(py + dy, 0, p.height - 1)) *
                 p.width +
             std::clamp(px + dx, 0, p.width - 1)) *
            4;
        rgba.insert(rgba.end(), {p.bgra[offset + 2], p.bgra[offset + 1],
                                 p.bgra[offset], 255});
      }
    auto center = static_cast<size_t>(r * (r * 2 + 1) + r) * 4;
    char hex[8];
    sprintf_s(hex, "#%02X%02X%02X", rgba[center], rgba[center + 1],
              rgba[center + 2]);
    return kacha::PixelPatch(hex, rgba, r * 2 + 1);
  } catch (const std::exception &e) {
    return Error(e);
  }
}
kacha::ErrorOr<int64_t>
NativeCaptureKitPlugin::RenderRedactedPreview(const std::string &sid,
                                              const std::string &id,
                                              const EncodableList &regions) {
  try {
    auto &f = impl_->Get(sid, id);
    auto pixels = *f.pixels;
    Redact(pixels, regions, f.scale);
    f.preview_rgba = Rgba(pixels);
    f.preview_buffer.buffer = f.preview_rgba.data();
    f.preview_buffer.width = pixels.width;
    f.preview_buffer.height = pixels.height;
    if (f.preview_id < 0) {
      f.preview_texture =
          std::make_unique<flutter::TextureVariant>(flutter::PixelBufferTexture(
              [&f](size_t, size_t) { return &f.preview_buffer; }));
      f.preview_id = impl_->registrar->texture_registrar()->RegisterTexture(
          f.preview_texture.get());
    }
    impl_->registrar->texture_registrar()->MarkTextureFrameAvailable(
        f.preview_id);
    return f.preview_id;
  } catch (const std::exception &e) {
    return Error(e);
  }
}
void NativeCaptureKitPlugin::ExportAnnotatedImage(
    const kacha::ExportRequest &request,
    std::function<void(kacha::ErrorOr<std::optional<std::string>>)> result) {
  try {
    auto &f = impl_->Get(request.session_id(), request.display_id());
    auto &rect = request.crop_rect_logical();
    if (rect.size() != 4 ||
        std::abs(f.scale - request.device_pixel_ratio()) > 0.001)
      throw std::runtime_error("Invalid crop");
    double v[4];
    for (int n = 0; n < 4; ++n) {
      v[n] = std::get<double>(rect[n]);
      if (!std::isfinite(v[n]))
        throw std::runtime_error("Invalid crop");
    }
    auto image = Crop(*f.pixels, static_cast<int>(std::round(v[0] * f.scale)),
                      static_cast<int>(std::round(v[1] * f.scale)),
                      static_cast<int>(std::round(v[2] * f.scale)),
                      static_cast<int>(std::round(v[3] * f.scale)));
    if (request.redactions())
      Redact(image, *request.redactions(), f.scale, v[0], v[1]);
    if (request.annotation_overlay_png())
      Composite(image, LoadImageBytes(*request.annotation_overlay_png()));
    std::wstring path;
    auto &pref = impl_->preferences;
    if (request.save_to_file()) {
      for (auto w : impl_->backgrounds)
        ShowWindow(w, SW_HIDE);
      ShowWindow(impl_->hwnd, SW_HIDE);
      path = SaveDialog(impl_->hwnd, L"png");
      for (auto w : impl_->backgrounds)
        ShowWindow(w, SW_SHOWNOACTIVATE);
      impl_->Move();
      if (path.empty()) {
        result(std::optional<std::string>());
        return;
      }
    } else if (request.copy_to_clipboard() &&
               pref.GetNamedBoolean(L"autoSave", false)) {
      auto folder = pref.GetNamedString(L"autoSavePath", L"");
      if (folder.empty())
        throw std::runtime_error("请重新选择自动保存目录。");
      path = std::wstring(folder) + L"\\Kacha-" +
             std::to_wstring(GetTickCount64()) + L".png";
    } else {
      path = TempFile(L"png");
    }
    SavePng(image, path);
    if (request.copy_to_clipboard())
      CopyImage(image, impl_->hwnd);
    result(std::optional<std::string>(Utf8(path)));
  } catch (const winrt::hresult_error &e) {
    result(Error(e));
  } catch (const std::exception &e) {
    result(Error(e));
  }
}
void NativeCaptureKitPlugin::RecognizeTextFromFile(
    const std::string &path,
    std::function<void(kacha::ErrorOr<std::string>)> result) {
  auto *i = impl_.get();
  auto alive = i->alive;
  i->workers.emplace_back([i, alive, path, result] {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      using namespace winrt::Windows;
      auto file = Storage::StorageFile::GetFileFromPathAsync(Wide(path)).get();
      auto stream = file.OpenAsync(Storage::FileAccessMode::Read).get();
      auto decoder =
          Graphics::Imaging::BitmapDecoder::CreateAsync(stream).get();
      auto bitmap = decoder
                        .GetSoftwareBitmapAsync(
                            Graphics::Imaging::BitmapPixelFormat::Bgra8,
                            Graphics::Imaging::BitmapAlphaMode::Premultiplied)
                        .get();
      auto engine = Media::Ocr::OcrEngine::TryCreateFromUserProfileLanguages();
      if (!engine)
        throw std::runtime_error(
            "请在 Windows 设置 → 时间和语言 → 语言选项中安装 OCR 语言包。");
      if (bitmap.PixelWidth() >
              static_cast<int>(Media::Ocr::OcrEngine::MaxImageDimension()) ||
          bitmap.PixelHeight() >
              static_cast<int>(Media::Ocr::OcrEngine::MaxImageDimension()))
        throw std::runtime_error("图片超出系统 OCR 尺寸限制，请缩小选区。");
      auto recognized = engine.RecognizeAsync(bitmap).get();
      std::vector<std::vector<std::string>> lines;
      for (const auto &line : recognized.Lines()) {
        std::vector<std::string> words;
        for (const auto &word : line.Words())
          words.push_back(winrt::to_string(word.Text()));
        lines.push_back(std::move(words));
      }
      auto text = JoinOcrLines(lines);
      if (*alive)
        i->Dispatch([result, text] { result(text); });
    } catch (const winrt::hresult_error &e) {
      auto error = Error(e);
      if (*alive)
        i->Dispatch([result, error] { result(error); });
    } catch (const std::exception &e) {
      auto error = Error(e);
      if (*alive)
        i->Dispatch([result, error] { result(error); });
    }
  });
}
std::optional<kacha::FlutterError> NativeCaptureKitPlugin::CreatePinWindow(
    const std::string &path, double scale,
    const flutter::EncodableList *logical_bounds) {
  try {
    if (!std::isfinite(scale) || scale <= 0)
      throw std::runtime_error("Invalid scale");
    auto image = std::make_shared<Pixels>(LoadImageFile(Wide(path)));
    POINT pt;
    GetCursorPos(&pt);
    auto monitor = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
    UINT x = 96, y = 96;
    GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &x, &y);
    LONG w = static_cast<LONG>(image->width / scale * x / 96);
    LONG h = static_cast<LONG>(image->height / scale * y / 96);
    LONG left = pt.x, top = pt.y;
    if (logical_bounds && logical_bounds->size() == 8) {
      double dx = std::get<double>((*logical_bounds)[0]);
      double dy = std::get<double>((*logical_bounds)[1]);
      double cx = std::get<double>((*logical_bounds)[4]);
      double cy = std::get<double>((*logical_bounds)[5]);
      left = static_cast<LONG>(std::round((dx + cx) * scale));
      top = static_cast<LONG>(std::round((dy + cy) * scale));
    }
    RECT r{left, top, left + w, top + h};
    impl_->pins.push_back(impl_->VisualWindow(image, r, true, path));
    return std::nullopt;
  } catch (const std::exception &e) {
    return Error(e);
  }
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::CopyImageFile(const std::string &path) {
  try {
    auto image = LoadImageFile(Wide(path));
    CopyImage(image, impl_->hwnd);
    return std::nullopt;
  } catch (const std::exception &e) {
    return Error(e);
  }
}
kacha::ErrorOr<std::string> NativeCaptureKitPlugin::GetPreferences() {
  try {
    auto p = impl_->preferences;
    p.Insert(L"actualShortcut",
             JsonValue::CreateStringValue(winrt::to_hstring(impl_->shortcut)));
    if (!p.HasKey(L"aiEndpoint"))
      p.Insert(L"aiEndpoint",
               JsonValue::CreateStringValue(
                   L"https://api.openai.com/v1/chat/completions"));
    if (!p.HasKey(L"aiModel"))
      p.Insert(L"aiModel", JsonValue::CreateStringValue(L""));
    if (!p.HasKey(L"language"))
      p.Insert(L"language", JsonValue::CreateStringValue(L"system"));
    PCREDENTIALW cred = nullptr;
    bool exists = CredReadW(L"Kacha-AI", CRED_TYPE_GENERIC, 0, &cred) != FALSE;
    if (cred)
      CredFree(cred);
    p.Insert(L"aiKeyConfigured", JsonValue::CreateBooleanValue(exists));
    return winrt::to_string(p.Stringify());
  } catch (const winrt::hresult_error &e) {
    return Error(e);
  }
}
void NativeCaptureKitPlugin::UpdatePreferences(
    const std::string &json,
    std::function<void(kacha::ErrorOr<std::string>)> result) {
  try {
    auto p = JsonObject::Parse(winrt::to_hstring(json));
    impl_->Shortcut(
        winrt::to_string(p.GetNamedString(L"shortcut", L"cmdShiftA")));
    bool startup = p.GetNamedBoolean(L"launchAtLogin", false);
    HKEY key;
    Check(HRESULT_FROM_WIN32(RegCreateKeyExW(
        HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run",
        0, nullptr, 0, KEY_WRITE, nullptr, &key, nullptr)));
    if (startup) {
      wchar_t executable[32768];
      GetModuleFileNameW(nullptr, executable, 32768);
      std::wstring command =
          L"\"" + std::wstring(executable) + L"\" --background";
      auto status = RegSetValueExW(
          key, L"Kacha", 0, REG_SZ,
          reinterpret_cast<const BYTE *>(command.c_str()),
          static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
      RegCloseKey(key);
      Check(HRESULT_FROM_WIN32(status));
    } else {
      RegDeleteValueW(key, L"Kacha");
      RegCloseKey(key);
    }
    WriteSetting(std::wstring(p.Stringify()));
    impl_->preferences = p;
    result(GetPreferences());
  } catch (const winrt::hresult_error &e) {
    result(Error(e));
  } catch (const std::exception &e) {
    result(Error(e));
  }
}
void NativeCaptureKitPlugin::PickAutoSaveFolder(
    std::function<void(kacha::ErrorOr<std::optional<std::string>>)> result) {
  try {
    auto folder = FolderDialog(impl_->hwnd);
    if (folder.empty()) {
      result(std::optional<std::string>());
      return;
    }
    impl_->preferences.Insert(L"autoSavePath",
                              JsonValue::CreateStringValue(folder));
    WriteSetting(std::wstring(impl_->preferences.Stringify()));
    result(std::optional<std::string>(Utf8(folder)));
  } catch (const winrt::hresult_error &e) {
    result(Error(e));
  } catch (const std::exception &e) {
    result(Error(e));
  }
}
kacha::ErrorOr<std::string> NativeCaptureKitPlugin::GetAiKey() {
  PCREDENTIALW cred = nullptr;
  if (!CredReadW(L"Kacha-AI", CRED_TYPE_GENERIC, 0, &cred)) {
    if (GetLastError() == ERROR_NOT_FOUND)
      return std::string();
    return kacha::FlutterError("credentials", "无法读取系统凭据库。");
  }
  std::string result(reinterpret_cast<char *>(cred->CredentialBlob),
                     cred->CredentialBlobSize);
  CredFree(cred);
  return result;
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::SetAiKey(const std::string &key) {
  if (key.empty()) {
    if (!CredDeleteW(L"Kacha-AI", CRED_TYPE_GENERIC, 0) &&
        GetLastError() != ERROR_NOT_FOUND)
      return kacha::FlutterError("credentials", "无法删除 API Key。");
    return std::nullopt;
  }
  CREDENTIALW c{};
  c.Type = CRED_TYPE_GENERIC;
  c.TargetName = const_cast<wchar_t *>(L"Kacha-AI");
  c.CredentialBlobSize = static_cast<DWORD>(key.size());
  c.CredentialBlob = reinterpret_cast<BYTE *>(const_cast<char *>(key.data()));
  c.Persist = CRED_PERSIST_LOCAL_MACHINE;
  c.UserName = const_cast<wchar_t *>(L"api-key");
  if (!CredWriteW(&c, 0))
    return kacha::FlutterError("credentials", "API Key 保存失败。");
  return std::nullopt;
}
void NativeCaptureKitPlugin::EditImage(
    const std::string &path,
    std::function<void(kacha::ErrorOr<kacha::CaptureSession>)> result) {
  try {
    auto &i = *impl_;
    if (!i.session.empty())
      throw std::runtime_error("已有截图正在进行。");
    auto f = std::make_unique<Impl::Frame>();
    f->id = "image";
    f->pixels = std::make_shared<Pixels>(LoadImageFile(Wide(path)));
    i.restore = true;
    i.previous = GetForegroundWindow();
    GetWindowRect(i.hwnd, &i.old_rect);
    i.old_style = GetWindowLongPtr(i.hwnd, GWL_STYLE);
    i.old_ex = GetWindowLongPtr(i.hwnd, GWL_EXSTYLE);
    i.overlay = true;
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    f->monitor = MonitorFromWindow(i.hwnd, MONITOR_DEFAULTTONEAREST);
    GetMonitorInfo(f->monitor, &info);
    UINT x = 96, y = 96;
    GetDpiForMonitor(f->monitor, MDT_EFFECTIVE_DPI, &x, &y);
    f->scale = std::max({x / 96.0,
                         static_cast<double>(f->pixels->width) /
                             (info.rcWork.right - info.rcWork.left),
                         static_cast<double>(f->pixels->height) /
                             (info.rcWork.bottom - info.rcWork.top)});
    f->rect = {info.rcWork.left, info.rcWork.top,
               info.rcWork.left +
                   static_cast<LONG>(f->pixels->width / f->scale * x / 96),
               info.rcWork.top +
                   static_cast<LONG>(f->pixels->height / f->scale * y / 96)};
    i.Register(*f);
    EncodableList list{EncodableValue(CustomEncodableValue(i.Describe(*f)))};
    i.frames[f->id] = std::move(f);
    i.session = NewId();
    i.active = "image";
    i.locked = true;
    SetWindowLongPtr(i.hwnd, GWL_STYLE, WS_POPUP | WS_VISIBLE);
    i.Move();
    SetForegroundWindow(i.hwnd);
    result(kacha::CaptureSession(i.session, i.active, list));
  } catch (const std::exception &e) {
    impl_->Cleanup();
    result(Error(e));
  }
}
std::optional<kacha::FlutterError>
NativeCaptureKitPlugin::RevealFile(const std::string &path) {
  std::wstring args = L"/select,\"" + Wide(path) + L"\"";
  ShellExecuteW(nullptr, L"open", L"explorer.exe", args.c_str(), nullptr,
                SW_SHOWNORMAL);
  return std::nullopt;
}
void NativeCaptureKitPlugin::StartLiveCapture(
    const kacha::LiveCaptureConfig &config,
    std::function<void(std::optional<kacha::FlutterError>)> result) {
  auto &i = *impl_;
  bool cleaned = false;
  try {
    if (i.live)
      throw std::runtime_error("已有录制进行中。");
    if (config.fps() != 30 && config.fps() != 60)
      throw std::runtime_error("录制帧率必须为 30 或 60。");
    auto &f = i.Get(config.session_id(), config.display_id());
    const auto &values = config.rect();
    if (values.size() != 4)
      throw std::runtime_error("无效选区。");
    double v[4];
    for (int n = 0; n < 4; ++n) {
      v[n] = std::get<double>(values[n]);
      if (!std::isfinite(v[n]))
        throw std::runtime_error("无效选区。");
    }
    if (v[0] < 0 || v[1] < 0 || v[2] < 32 || v[3] < 32 ||
        (v[0] + v[2]) * f.scale > f.pixels->width ||
        (v[1] + v[3]) * f.scale > f.pixels->height)
      throw std::runtime_error("录制选区超出屏幕。");
    if (config.mode() != "scroll" && config.mode() != "gif" &&
        config.mode() != "mp4")
      throw std::runtime_error("Windows 支持 MP4、GIF 和长截图。");
    RECT crop{static_cast<LONG>(std::round(v[0] * f.scale)),
              static_cast<LONG>(std::round(v[1] * f.scale)),
              static_cast<LONG>(std::round((v[0] + v[2]) * f.scale)),
              static_cast<LONG>(std::round((v[1] + v[3]) * f.scale))};
    RECT global{f.rect.left + crop.left, f.rect.top + crop.top,
                f.rect.left + crop.right, f.rect.top + crop.bottom};
    auto monitor = f.monitor;
    i.live_mode = config.mode();
    i.live = std::make_shared<WindowsLive>();
    auto *impl = &i;
    auto alive = i.alive;
    i.live->progress = [impl, alive](int h, double seconds,
                                     const std::string &message) {
      if (!*alive)
        return;
      auto now = std::chrono::steady_clock::now();
      const bool publish_ui =
          now - impl->last_progress >= std::chrono::milliseconds(200);
      if (publish_ui)
        impl->last_progress = now;
      impl->Dispatch([impl, alive, h, seconds, message, publish_ui] {
        if (!*alive || !impl->live)
          return;
        impl->scroll_height = h;
        impl->scroll_mismatch = message.find("未找到") != std::string::npos;
        impl->HideMainWindow();
        if (!publish_ui)
          return;
        SetWindowTextW(
            impl->live_label,
            Wide(message + " · " + std::to_string(h) + " px").c_str());
        impl->events.OnLiveCaptureProgress(impl->live_mode, h, seconds, message,
                                           Success, Ignore);
      });
    };
    i.live->failed = [impl, alive](const std::string &message) {
      if (*alive)
        impl->Dispatch([impl, alive, message] {
          if (*alive) {
            SetWindowTextW(impl->live_label, Wide(message).c_str());
            impl->Notice(Wide(message));
          }
        });
    };
    i.restore = false;
    i.Cleanup();
    cleaned = true;
    i.HideMainWindow();
    SetWindowDisplayAffinity(i.hwnd, WDA_EXCLUDEFROMCAPTURE);
    // Topmost pins can sit above Chrome, steal SendInput wheel events, and
    // freeze non-scrolling pixels into the stitch. Hide them for the session.
    i.SetPinsConcealed(true);
    DwmFlush();
    if (config.mode() == "scroll") {
      i.scroll_point = {(global.left + global.right) / 2,
                        (global.top + global.bottom) / 2};
      i.scroll_root =
          RootWindowAtPoint(i.scroll_point, GetCurrentProcessId());
      i.scroll_target = WindowFromPoint(i.scroll_point);
      if (!i.scroll_target ||
          GetAncestor(i.scroll_target, GA_ROOT) != i.scroll_root)
        i.scroll_target = i.scroll_root;
      DWORD pid = 0;
      if (i.scroll_root)
        GetWindowThreadProcessId(i.scroll_root, &pid);
      if (!i.scroll_root || pid == GetCurrentProcessId())
        throw std::runtime_error("请在可滚动窗口内选择区域。");
      if (!GetWindowRect(i.scroll_root, &i.scroll_bounds))
        throw std::runtime_error("无法读取滚动窗口位置。");
      SetForegroundWindow(i.scroll_root);
      i.scroll_height = 0;
      i.scroll_mismatch = false;
      i.scroll_clock_origin =
          std::chrono::duration<double>(
              std::chrono::steady_clock::now().time_since_epoch())
              .count();
      i.scroll_pacer.Begin(0);
      ParkScrollCursor(i.scroll_point, &i.scroll_cursor);
      i.scroll_cursor_parked = true;
    }
    i.live->Start(monitor, crop, config.mode(), static_cast<int>(config.fps()),
                  config.system_audio(), config.microphone());
    i.LiveControls(global);
    i.HideMainWindow();
    if (config.mode() == "scroll")
      SetTimer(i.hwnd, kScrollTimer, 150, nullptr);
    i.events.OnLiveCaptureProgress(config.mode(), 0, 0, "采集已开始", Success,
                                   Ignore);
    result(std::nullopt);
  } catch (const winrt::hresult_error &e) {
    i.live.reset();
    i.CloseLiveControls();
    if (cleaned)
      i.ShowMainWindow();
    result(Error(e));
    i.events.OnCaptureInterrupted(winrt::to_string(e.message()), Success,
                                  Ignore);
  } catch (const std::exception &e) {
    i.live.reset();
    i.CloseLiveControls();
    if (cleaned)
      i.ShowMainWindow();
    result(Error(e));
    i.events.OnCaptureInterrupted(e.what(), Success, Ignore);
  }
}
void NativeCaptureKitPlugin::FinishLiveCapture(
    bool cancel,
    std::function<void(kacha::ErrorOr<std::optional<std::string>>)> result) {
  auto *i = impl_.get();
  if (!i->live || i->finishing_live) {
    result(kacha::FlutterError("not-recording", "没有可结束的录制。"));
    return;
  }
  i->finishing_live = true;
  KillTimer(i->hwnd, kScrollTimer);
  SetWindowTextW(i->live_label, L"正在保存…");
  auto live = i->live;
  auto alive = i->alive;
  auto mode = i->live_mode;
  i->workers.emplace_back([i, live, alive, cancel, result, mode] {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      auto path = live->Finish(cancel);
      if (*alive)
        i->Dispatch([i, alive, path, cancel, result, mode] {
          if (!*alive)
            return;
          i->live.reset();
          i->finishing_live = false;
          i->CloseLiveControls();
          i->ShowMainWindow();
          try {
            std::wstring final_path = path;
            if (!cancel && mode != "scroll") {
              auto chosen =
                  SaveDialog(i->hwnd, Wide(mode));
              if (!chosen.empty()) {
                if (!CopyFileW(path.c_str(), chosen.c_str(), FALSE))
                  throw std::runtime_error("文件保存失败，临时文件仍然保留。");
                DeleteFileW(path.c_str());
                final_path = chosen;
              }
            }
            i->events.OnLiveCaptureCompleted(Utf8(final_path), mode, Success,
                                             Ignore);
            result(final_path.empty()
                       ? std::optional<std::string>()
                       : std::optional<std::string>(Utf8(final_path)));
          } catch (const std::exception &e) {
            i->Notice(Wide(e.what()));
            i->events.OnLiveCaptureCompleted(Utf8(path), mode, Success, Ignore);
            result(Error(e));
          }
        });
    } catch (const winrt::hresult_error &e) {
      auto error = Error(e);
      if (*alive)
        i->Dispatch([i, alive, error, result] {
          if (!*alive)
            return;
          i->live.reset();
          i->finishing_live = false;
          i->CloseLiveControls();
          i->ShowMainWindow();
          i->events.OnCaptureInterrupted("系统已中断录制。", Success, Ignore);
          result(error);
        });
    } catch (const std::exception &e) {
      auto error = Error(e);
      if (*alive)
        i->Dispatch([i, alive, error, result] {
          if (!*alive)
            return;
          i->live.reset();
          i->finishing_live = false;
          i->CloseLiveControls();
          i->ShowMainWindow();
          i->events.OnCaptureInterrupted("录制保存失败。", Success, Ignore);
          result(error);
        });
    }
  });
}
} // namespace native_capture_kit

namespace native_capture_kit {
kacha::ErrorOr<bool> NativeCaptureKitPlugin::RequestAutoScrollAccess() {
  return true;
}
} // namespace native_capture_kit
