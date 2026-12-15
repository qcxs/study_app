#include "utils.h"

#include <flutter_windows.h>
#include <io.h>
#include <stdio.h>
#include <windows.h>

#include <iostream>

void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE *unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

std::vector<std::string> GetCommandLineArguments() {
  // Convert the UTF-16 command line arguments to UTF-8 for the Engine to use.
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  // Skip the first argument as it's the binary name.
  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

std::string Utf8FromUtf16(const wchar_t* utf16_string) {  if (utf16_string == nullptr) {
    return std::string();
  }
  // First, find the length of the string with a safe upper bound (CWE-126).
  // UNICODE_STRING_MAX_CHARS (32767) is the maximum length of a UNICODE_STRING.
  int input_length = static_cast<int>(wcsnlen(utf16_string, UNICODE_STRING_MAX_CHARS));
  // Now use that bounded length to determine the required buffer size.
  // When an explicit length is passed, WideCharToMultiByte does not include
  // the null terminator in its returned size.
  int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, nullptr, 0, nullptr, nullptr);
  std::string utf8_string;
  if (target_length == 0 || static_cast<size_t>(target_length) > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}

namespace {

// `<APPDATA>\study_app\window.ini`（目录不存在就建）。
// 与 Dart 侧 `AppPaths`（%APPDATA%\study_app）保持一致，卸载/清理能一起带走。
std::wstring WindowIniPath() {
  wchar_t appdata[MAX_PATH] = {0};
  DWORD len = ::GetEnvironmentVariableW(L"APPDATA", appdata, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) {
    return std::wstring();
  }
  std::wstring dir(appdata);
  dir += L"\\study_app";
  ::CreateDirectoryW(dir.c_str(), nullptr);  // 已存在会失败，忽略
  dir += L"\\window.ini";
  return dir;
}

int ReadIniInt(const std::wstring& path, const wchar_t* key, int fallback) {
  if (path.empty()) return fallback;
  return static_cast<int>(
      ::GetPrivateProfileIntW(L"window", key, fallback, path.c_str()));
}

// 进程内"上次写盘的值"：同一份摆放重复保存时连文件都不打开。
//
// 窗口尺寸抖动（拖一下、最大化再还原）不应该变成一串写盘操作。
// 正常路径只有关窗时调一次；这里再兜一层，防止将来有人加别的调用点。
struct PlacementSnapshot {
  bool has = false;
  int x = 0;
  int y = 0;
  int width = 0;
  int height = 0;
};

PlacementSnapshot g_last_saved;

// 整文件一次写完（先写 .tmp 再原子替换）。
//
// 不用 `WritePrivateProfileStringW`：它每写一个键就把整个 ini 重写一遍，
// 5 个键 = 5 次 IO。这里一次写完，且切换瞬间断电也不会留下半个文件。
bool WritePlacementFile(const std::wstring& path, int x, int y, int width,
                        int height) {
  wchar_t wide[256];
  const int wide_len = ::swprintf_s(
      wide, L"[window]\r\nx=%d\r\ny=%d\r\nwidth=%d\r\nheight=%d\r\n", x, y,
      width, height);
  if (wide_len <= 0) return false;

  // 内容全是 ASCII，UTF-8 与 ANSI 等价；写 UTF-8 不依赖当前代码页
  char utf8[256];
  const int utf8_len = ::WideCharToMultiByte(CP_UTF8, 0, wide, -1, utf8,
                                            sizeof(utf8), nullptr, nullptr);
  if (utf8_len <= 0) return false;

  const std::wstring tmp = path + L".tmp";
  HANDLE file = ::CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr,
                              CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;

  DWORD written = 0;
  const BOOL ok = ::WriteFile(file, utf8, static_cast<DWORD>(utf8_len - 1),
                              &written, nullptr);
  ::CloseHandle(file);
  if (!ok) {
    ::DeleteFileW(tmp.c_str());
    return false;
  }
  return ::MoveFileExW(tmp.c_str(), path.c_str(),
                       MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0;
}

}  // namespace

WindowPlacementInfo LoadWindowPlacement() {
  WindowPlacementInfo info;
  const std::wstring path = WindowIniPath();
  if (path.empty()) return info;

  info.x = ReadIniInt(path, L"x", 0);
  info.y = ReadIniInt(path, L"y", 0);
  info.width = ReadIniInt(path, L"width", 0);
  info.height = ReadIniInt(path, L"height", 0);
  // `maximized` 键不参与配置（最大化不计入，见 utils.h 的说明）

  // 尺寸下限：太小就没法用了（也让"误写 0"直接作废）
  if (info.width < 800 || info.height < 600) {
    return info;
  }
  // 必须落在某块真实显示器上，否则（拔了外接屏）会开到看不见的地方
  RECT rect = {info.x, info.y, info.x + info.width, info.y + info.height};
  if (::MonitorFromRect(&rect, MONITOR_DEFAULTTONULL) == nullptr) {
    return info;
  }
  info.valid = true;

  // 把刚读到的值记成"已保存"：启动后原样关闭时不必再写一遍文件
  // （窗口没动就不产生任何 IO）
  g_last_saved.has = true;
  g_last_saved.x = info.x;
  g_last_saved.y = info.y;
  g_last_saved.width = info.width;
  g_last_saved.height = info.height;
  return info;
}

void SaveWindowPlacement(HWND hwnd) {
  if (hwnd == nullptr) return;
  const std::wstring path = WindowIniPath();
  if (path.empty()) return;

  WINDOWPLACEMENT wp;
  wp.length = sizeof(WINDOWPLACEMENT);
  if (!::GetWindowPlacement(hwnd, &wp)) return;

  // rcNormalPosition 是"还原后"的矩形：最大化/最小化时也能拿到普通窗口的大小，
  // 所以最大化状态关窗 → 下次仍以普通窗口打开（最大化不计入配置）。
  const RECT& r = wp.rcNormalPosition;
  const int x = r.left;
  const int y = r.top;
  const int width = r.right - r.left;
  const int height = r.bottom - r.top;

  // 太小/无效的矩形不写：避免"某个瞬间拿到 0"把好配置覆盖掉
  if (width < 200 || height < 150) return;

  // 与上次写盘的值相同 → 不写（窗口没动过就不该产生 IO）
  if (g_last_saved.has && g_last_saved.x == x && g_last_saved.y == y &&
      g_last_saved.width == width && g_last_saved.height == height) {
    return;
  }

  if (!WritePlacementFile(path, x, y, width, height)) return;
  g_last_saved.has = true;
  g_last_saved.x = x;
  g_last_saved.y = y;
  g_last_saved.width = width;
  g_last_saved.height = height;
}
