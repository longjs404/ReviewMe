#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "utils.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 41;
constexpr UINT kTrayId = 1;
constexpr UINT kMenuShow = 40101;
constexpr UINT kMenuQuick = 40102;
constexpr UINT kMenuQuit = 40103;

std::wstring Utf16(const std::string& s) {
  if (s.empty()) return std::wstring();
  int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(n, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), out.data(), n);
  return out;
}

const flutter::EncodableValue* Arg(const flutter::EncodableMap& m, const char* key) {
  auto it = m.find(flutter::EncodableValue(std::string(key)));
  return it == m.end() ? nullptr : &it->second;
}

bool BoolOf(const flutter::EncodableValue* v, bool fallback) {
  if (v == nullptr) return fallback;
  if (const auto* b = std::get_if<bool>(v)) return *b;
  return fallback;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool start_hidden)
    : project_(project), start_hidden_(start_hidden) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  taskbar_created_ = ::RegisterWindowMessageW(L"TaskbarCreated");

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!start_hidden_) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  TrayRemove();
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetupChannel() {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "reviewme/native",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HandleCall(call, std::move(result));
      });
}

void FlutterWindow::HandleCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& m = call.method_name();
  const flutter::EncodableValue* args = call.arguments();
  if (m == "trayShow") {
    std::wstring tip = tray_tip_;
    if (args != nullptr) {
      if (const auto* s = std::get_if<std::string>(args)) tip = Utf16(*s);
    }
    TrayAdd(tip);
    result->Success();
  } else if (m == "trayHide") {
    TrayRemove();
    result->Success();
  } else if (m == "setCloseToTray") {
    close_to_tray_ = BoolOf(args, true);
    result->Success();
  } else if (m == "showWindow") {
    BringToFront();
    result->Success();
  } else if (m == "setCompact") {
    bool compact = false, on_top = false;
    if (args != nullptr) {
      if (const auto* map = std::get_if<flutter::EncodableMap>(args)) {
        compact = BoolOf(Arg(*map, "compact"), false);
        on_top = BoolOf(Arg(*map, "onTop"), false);
      }
    }
    SetCompact(compact, on_top);
    result->Success();
  } else if (m == "setAlwaysOnTop") {
    ::SetWindowPos(GetHandle(), BoolOf(args, false) ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    result->Success();
  } else if (m == "quit") {
    quitting_ = true;
    TrayRemove();
    result->Success();
    ::PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
  } else if (m == "getInitialLink") {
    // Windows 上链接通过命令行参数交给 Dart。
    result->Success();
  } else if (m == "setSecure") {
    // 截屏时窗口显示为黑色（Windows 10 2004 起支持）。
    constexpr DWORD kExcludeFromCapture = 0x00000011;
    ::SetWindowDisplayAffinity(GetHandle(), BoolOf(args, false) ? kExcludeFromCapture : WDA_NONE);
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::SendToDart(const std::string& method, const std::string& arg) {
  if (!channel_) return;
  channel_->InvokeMethod(method, std::make_unique<flutter::EncodableValue>(arg));
}

void FlutterWindow::TrayAdd(const std::wstring& tooltip) {
  tray_tip_ = tooltip;
  tray_ = {};
  tray_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_.hWnd = GetHandle();
  tray_.uID = kTrayId;
  tray_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_.uCallbackMessage = kTrayMessage;
  tray_.hIcon = static_cast<HICON>(::LoadImageW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON),
                                                IMAGE_ICON, ::GetSystemMetrics(SM_CXSMICON),
                                                ::GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR));
  if (tray_.hIcon == nullptr) tray_.hIcon = ::LoadIconW(nullptr, IDI_APPLICATION);
  wcsncpy_s(tray_.szTip, tray_tip_.c_str(), _TRUNCATE);
  if (tray_visible_) {
    ::Shell_NotifyIconW(NIM_MODIFY, &tray_);
  } else {
    tray_visible_ = ::Shell_NotifyIconW(NIM_ADD, &tray_) != FALSE;
  }
}

void FlutterWindow::TrayRemove() {
  if (!tray_visible_) return;
  ::Shell_NotifyIconW(NIM_DELETE, &tray_);
  tray_visible_ = false;
}

void FlutterWindow::ShowTrayMenu() {
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, kMenuShow, L"显示 ReviewMe");
  ::AppendMenuW(menu, MF_STRING, kMenuQuick, L"今日速填");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"退出");
  POINT pt;
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(GetHandle());
  UINT cmd = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, pt.x, pt.y, 0, GetHandle(), nullptr);
  ::DestroyMenu(menu);
  ::PostMessageW(GetHandle(), WM_NULL, 0, 0);
  switch (cmd) {
    case kMenuShow:
      BringToFront();
      SendToDart("onTray", "show");
      break;
    case kMenuQuick:
      BringToFront();
      SendToDart("onTray", "quick");
      break;
    case kMenuQuit:
      SendToDart("onTray", "quit");
      // Dart 没响应时也要能退出
      quitting_ = true;
      ::SetTimer(GetHandle(), 1, 3000, nullptr);
      break;
  }
}

void FlutterWindow::BringToFront() {
  HWND hwnd = GetHandle();
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  ::SetForegroundWindow(hwnd);
}

void FlutterWindow::SetCompact(bool compact, bool on_top) {
  HWND hwnd = GetHandle();
  if (compact && !compact_) {
    saved_placement_.length = sizeof(WINDOWPLACEMENT);
    ::GetWindowPlacement(hwnd, &saved_placement_);
    if (::IsZoomed(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
    HMONITOR mon = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    MONITORINFO mi = {sizeof(MONITORINFO)};
    ::GetMonitorInfoW(mon, &mi);
    UINT dpi = FlutterDesktopGetDpiForMonitor(mon);
    double scale = dpi / 96.0;
    int w = static_cast<int>(480 * scale), h = static_cast<int>(760 * scale);
    RECT wa = mi.rcWork;
    if (h > wa.bottom - wa.top - 20) h = wa.bottom - wa.top - 20;
    int x = wa.right - w - static_cast<int>(16 * scale);
    int y = wa.bottom - h - static_cast<int>(16 * scale);
    ::SetWindowPos(hwnd, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, x, y, w, h, SWP_SHOWWINDOW);
    compact_ = true;
    BringToFront();
  } else if (!compact && compact_) {
    ::SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    if (saved_placement_.length == sizeof(WINDOWPLACEMENT)) ::SetWindowPlacement(hwnd, &saved_placement_);
    compact_ = false;
    BringToFront();
  } else if (compact) {
    ::SetWindowPos(hwnd, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
    BringToFront();
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // 关闭按钮：有托盘图标时缩到托盘，提醒照常
  if (message == WM_CLOSE && close_to_tray_ && tray_visible_ && !quitting_) {
    ::ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (message == kTrayMessage) {
    switch (LOWORD(lparam)) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        BringToFront();
        SendToDart("onTray", "show");
        break;
      case WM_RBUTTONUP:
      case WM_CONTEXTMENU:
        ShowTrayMenu();
        break;
    }
    return 0;
  }
  if (message == WM_COPYDATA) {
    const auto* cds = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (cds != nullptr && cds->dwData == kReviewMeCopyDataId) {
      std::string link;
      if (cds->cbData > 0 && cds->lpData != nullptr) {
        link.assign(static_cast<const char*>(cds->lpData), cds->cbData);
      }
      BringToFront();
      if (!link.empty()) SendToDart("onLink", link);
      return TRUE;
    }
  }
  if (message == WM_TIMER && wparam == 1) {
    ::KillTimer(hwnd, 1);
    TrayRemove();
    ::DestroyWindow(hwnd);
    return 0;
  }
  if (taskbar_created_ != 0 && message == taskbar_created_ && tray_visible_) {
    // 资源管理器重启后托盘图标会丢，重新加上
    tray_visible_ = false;
    TrayAdd(tray_tip_);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
