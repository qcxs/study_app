#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // 让 WebView2 打开本地调试端口，宿主才能用 CDP 读到 HttpOnly cookie
  // 必须在第一个 WebView2 环境创建之前设置，故放在 runner 而不是 Dart。
  // 端口只绑 127.0.0.1；不需要时删掉这两行即可，Dart 侧会自动回落 document.cookie。
  ::SetEnvironmentVariableW(
      L"WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
      L"--remote-debugging-port=9223");

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"学习通 Study", origin, size)) {
    return EXIT_FAILURE;
  }
  // 恢复上次退出时的窗口位置/大小（`window.ini`，见 SaveWindowPlacement）。
  // **只恢复普通窗口**：最大化/最小化状态退出时存的是 `rcNormalPosition`
  // （还原后的矩形），这里固定 SW_SHOWNORMAL —— 最大化不计入配置，
  // 所以不会出现"上次最大化，这次一开就满屏"。
  const WindowPlacementInfo placement = LoadWindowPlacement();
  if (placement.valid) {
    WINDOWPLACEMENT wp;
    wp.length = sizeof(WINDOWPLACEMENT);
    wp.flags = 0;
    wp.showCmd = SW_SHOWNORMAL;
    wp.ptMinPosition = {0, 0};
    wp.ptMaxPosition = {0, 0};
    wp.rcNormalPosition = {placement.x, placement.y,
                           placement.x + placement.width,
                           placement.y + placement.height};
    ::SetWindowPlacement(window.GetHandle(), &wp);
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
