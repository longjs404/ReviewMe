#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

// 已经有一个 ReviewMe 在运行时：把链接（或只是“显示窗口”）转给它，然后退出。
bool ForwardToRunningInstance(const std::vector<std::string>& args) {
  HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kReviewMeWindowTitle);
  if (existing == nullptr) {
    return false;
  }
  std::string link;
  for (const auto& a : args) {
    if (a.rfind("reviewme:", 0) == 0 || a.rfind("REVIEWME:", 0) == 0) {
      link = a;
      break;
    }
  }
  ::AllowSetForegroundWindow(ASFW_ANY);
  COPYDATASTRUCT cds;
  cds.dwData = kReviewMeCopyDataId;
  cds.cbData = static_cast<DWORD>(link.size());
  cds.lpData = link.empty() ? nullptr : const_cast<char*>(link.data());
  DWORD_PTR result = 0;
  ::SendMessageTimeoutW(existing, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&cds),
                        SMTO_ABORTIFHUNG, 5000, &result);
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  std::vector<std::string> command_line_arguments = GetCommandLineArguments();

  bool smoke = false, minimized = false;
  for (const auto& a : command_line_arguments) {
    if (a.rfind("--smoke-test=", 0) == 0) smoke = true;
    if (a == "--minimized") minimized = true;
  }

  // 单实例：第二次启动（包括点 reviewme:// 链接）交给已经在运行的窗口。
  HANDLE mutex = nullptr;
  if (!smoke) {
    mutex = ::CreateMutexW(nullptr, TRUE, L"Local\\ReviewMe-SingleInstance-6a2d9f14");
    if (mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
      for (int i = 0; i < 20; i++) {
        if (ForwardToRunningInstance(command_line_arguments)) {
          ::CloseHandle(mutex);
          return EXIT_SUCCESS;
        }
        // 另一个实例可能还在启动，稍等再找它的窗口
        ::Sleep(250);
      }
    }
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, minimized);
  Win32Window::Point origin(80, 60);
  Win32Window::Size size(1280, 820);
  if (!window.Create(kReviewMeWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (mutex != nullptr) {
    ::ReleaseMutex(mutex);
    ::CloseHandle(mutex);
  }
  return EXIT_SUCCESS;
}
