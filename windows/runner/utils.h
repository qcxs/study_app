#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <windows.h>

#include <string>
#include <vector>

// Creates a console for the process, and redirects stdout and stderr to
// it for both the runner and the Flutter library.
void CreateAndAttachConsole();

// Takes a null-terminated wchar_t* encoded in UTF-16 and returns a std::string
// encoded in UTF-8. Returns an empty std::string on failure.
std::string Utf8FromUtf16(const wchar_t* utf16_string);

// Gets the command line arguments passed in as a std::vector<std::string>,
// encoded in UTF-8. Returns an empty std::vector<std::string> on failure.
std::vector<std::string> GetCommandLineArguments();

// 上次退出时的窗口位置/大小（**物理像素**，屏坐标）。
//
// 存 `<APPDATA>\study_app\window.ini`（与 Dart 侧 `AppPaths` 同一个数据目录）。
// 读到非法值（越界/过小）时 `valid == false`，调用方用默认尺寸。
//
// **只记普通窗口**：最大化/最小化状态下退出，存的是 `rcNormalPosition`
// （即"还原后"的矩形），下次启动一律以普通窗口打开。这样最大化不会把
// 一个满屏尺寸写进配置，也不会让用户"关一次后再也回不到窗口状态"。
struct WindowPlacementInfo {
  bool valid = false;
  int x = 0;
  int y = 0;
  int width = 0;
  int height = 0;
};

// 读上次的窗口摆放；`valid == false` 表示没有记录或记录不可用。
WindowPlacementInfo LoadWindowPlacement();

// 把当前窗口摆放写盘（只在 `WM_CLOSE` 调用一次）。
//
// 内部做了两层"不重复写"：
//   1. 与上次写盘/读盘的值相同 → 直接返回（连文件都不打开）；
//   2. 真有变化时**整文件一次写完**（先写 .tmp 再原子替换），
//      不用 `WritePrivateProfileStringW` 的 5 次全量重写。
// 所以拖动/缩放窗口期间不写盘，关窗时最多 1 次 IO。
void SaveWindowPlacement(HWND hwnd);

#endif  // RUNNER_UTILS_H_
