#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>
#include <string>

#include "win32_window.h"

// 窗口标题，也用来让第二个实例找到正在运行的窗口。
inline constexpr const wchar_t kReviewMeWindowTitle[] = L"ReviewMe 复盘";
// WM_COPYDATA 的标识。
inline constexpr ULONG_PTR kReviewMeCopyDataId = 0x524D4C4B;  // 'RMLK'

// 承载 Flutter 的窗口，另外负责：托盘图标和菜单、关闭时缩到托盘、
// 接收第二个实例转来的链接、速填时缩小并置顶。通道名 reviewme/native。
class FlutterWindow : public Win32Window {
 public:
  // [start_hidden]：开机自启（--minimized）时只显示托盘图标，不弹窗口。
  FlutterWindow(const flutter::DartProject& project, bool start_hidden = false);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupChannel();
  void HandleCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void TrayAdd(const std::wstring& tooltip);
  void TrayRemove();
  void ShowTrayMenu();
  void BringToFront();
  void SetCompact(bool compact, bool on_top);
  void SendToDart(const std::string& method, const std::string& arg);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  NOTIFYICONDATAW tray_ = {};
  bool tray_visible_ = false;
  std::wstring tray_tip_ = L"ReviewMe 复盘";
  bool close_to_tray_ = true;
  bool quitting_ = false;
  bool compact_ = false;
  WINDOWPLACEMENT saved_placement_ = {};
  UINT taskbar_created_ = 0;
  bool start_hidden_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
