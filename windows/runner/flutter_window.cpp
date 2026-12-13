#include "flutter_window.h"

#include <shlobj.h>
#include <wtsapi32.h>

#include <chrono>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT_PTR kReviveTimer = 0x5150;
// Delays (ms) of the revive rounds after a resume: right away the GPU/driver
// may still be waking up, so repeat a few times.
constexpr UINT kReviveDelays[] = {1000, 2000, 5000};
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

// %LOCALAPPDATA%\Domikosha POS\logs\native.log (shared with the Dart log dir).
void FlutterWindow::Log(const std::wstring& line) {
  PWSTR base = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &base))) return;
  std::filesystem::path dir = std::filesystem::path(base) / L"Domikosha POS" / L"logs";
  CoTaskMemFree(base);
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  const auto file = dir / L"native.log";
  if (std::filesystem::exists(file, ec) && std::filesystem::file_size(file, ec) > 1024 * 1024) {
    std::filesystem::rename(file, dir / L"native.old.log", ec);
  }
  std::wofstream out(file, std::ios::app);
  std::time_t now = std::time(nullptr);
  std::tm tm{};
  localtime_s(&tm, &now);
  wchar_t stamp[32];
  wcsftime(stamp, 32, L"%Y-%m-%d %H:%M:%S", &tm);
  out << stamp << L"  " << line << L"\n";
}

void FlutterWindow::ScheduleRevive(const wchar_t* reason) {
  Log(std::wstring(L"revive scheduled: ") + reason);
  revive_round_ = 0;
  SetTimer(GetHandle(), kReviveTimer, kReviveDelays[0], nullptr);
}

void FlutterWindow::Revive() {
  if (!flutter_controller_ || !flutter_controller_->view()) return;
  HWND view = flutter_controller_->view()->GetNativeWindow();
  RECT rect = GetClientArea();
  const int w = rect.right - rect.left;
  const int h = rect.bottom - rect.top;
  if (w > 1 && h > 1) {
    // A real size change makes the engine rebuild its render surface.
    MoveWindow(view, rect.left, rect.top, w, h - 1, TRUE);
    MoveWindow(view, rect.left, rect.top, w, h, TRUE);
  }
  flutter_controller_->ForceRedraw();
  SetFocus(view);
  Log(L"revive round " + std::to_wstring(revive_round_ + 1) + L" (" + std::to_wstring(w) + L"x" +
      std::to_wstring(h) + L")");
}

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  // Lock/unlock notifications (WM_WTSSESSION_CHANGE).
  WTSRegisterSessionNotification(GetHandle(), NOTIFY_FOR_THIS_SESSION);
  Log(L"started");

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  KillTimer(GetHandle(), kReviveTimer);
  WTSUnRegisterSessionNotification(GetHandle());
  Log(L"window destroyed");
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_POWERBROADCAST:
      if (wparam == PBT_APMSUSPEND) Log(L"system going to sleep");
      if (wparam == PBT_APMRESUMEAUTOMATIC || wparam == PBT_APMRESUMESUSPEND) {
        ScheduleRevive(L"resume from sleep");
      }
      break;
    case WM_DISPLAYCHANGE:
      ScheduleRevive(L"display change");
      break;
    case WM_WTSSESSION_CHANGE:
      if (wparam == WTS_SESSION_UNLOCK) ScheduleRevive(L"session unlocked");
      break;
    case WM_TIMER:
      if (wparam == kReviveTimer) {
        KillTimer(hwnd, kReviveTimer);
        Revive();
        if (++revive_round_ < static_cast<int>(std::size(kReviveDelays))) {
          SetTimer(hwnd, kReviveTimer, kReviveDelays[revive_round_], nullptr);
        }
        return 0;
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
