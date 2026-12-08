#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Enforce single-instance mutex on Windows Desktop to prevent concurrent
  // write connections to the local SQLite WAL database files.
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, L"RAWAJ_SingleInstance_Mutex");
  if (mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"RAWAJ");
    if (existing != nullptr) {
      ::SetForegroundWindow(existing);
    }
    ::CloseHandle(mutex);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  const HRESULT com_init = ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 800);
  if (!window.Create(L"RAWAJ", origin, size)) {
    ::MessageBoxW(
        nullptr,
        // Windows 7/8 are not supported: Flutter 3.22+ dropped them, so the
        // advice here is about the supported targets only.
        L"RAWAJ could not start on this device.\n"
        L"RAWAJ requires Windows 10 or later (Windows 10/11, x64).\n"
        L"Windows 7, 8 and 8.1 are not supported by Flutter 3.22+.\n"
        L"If you are on Windows 10 or 11, check that:\n"
        L"1) the whole Release folder was copied, not just the .exe\n"
        L"2) Visual C++ Redistributable 2015-2022 (x64) is installed\n"
        L"3) the graphics driver is up to date\n"
        L"See docs/WINDOWS_COMPATIBILITY.md.",
        L"RAWAJ - Startup Error",
        MB_OK | MB_ICONERROR);
    if (SUCCEEDED(com_init)) {
      ::CoUninitialize();
    }
    if (mutex != nullptr) {
      ::CloseHandle(mutex);
    }
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (SUCCEEDED(com_init)) {
    ::CoUninitialize();
  }
  if (mutex != nullptr) {
    ::CloseHandle(mutex);
  }
  return EXIT_SUCCESS;
}
