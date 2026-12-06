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
        L"\u062a\u0639\u0630\u0631 \u062a\u0634\u063a\u064a\u0644 \u0628\u0631\u0646\u0627\u0645\u062c RAWAJ \u0639\u0644\u0649 \u0647\u0630\u0627 \u0627\u0644\u062c\u0647\u0627\u0632.\n"
        L"\u0639\u0644\u0649 Windows 7\u060c \u064a\u0631\u062c\u0649 \u0627\u0644\u062a\u0623\u0643\u062f \u0645\u0646 \u062a\u062b\u0628\u064a\u062a:\n"
        L"1) Windows 7 Service Pack 1 (SP1)\n"
        L"2) Universal CRT (KB2999226)\n"
        L"3) Platform Update (KB2670838)\n"
        L"4) Visual C++ Redistributable 2015-2022 (x64)",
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
