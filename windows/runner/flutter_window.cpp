#include "flutter_window.h"

#include <dwmapi.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  // Square corners: the client area is extended over the whole window
  // (see MessageHandler), so Win11 DWM rounding would clip the Flutter
  // surface corners. 33 = DWMWA_WINDOW_CORNER_PREFERENCE,
  // 1 = DWMWCP_DONOTROUND. No-op on Windows < 11.
  {
    const DWORD preference = 1;
    DwmSetWindowAttribute(GetHandle(), 33, &preference, sizeof(preference));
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
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Frameless client extension, handled here BEFORE plugin delegates.
  // window_manager's hidden-titlebar mode shrinks the client area by 8px
  // on the left/right/bottom (its resize hit area), which leaves a
  // visible window-background strip around the Flutter surface — a
  // "frame" along the edges, most noticeable in the corners against the
  // deep-accent title bar/sidebar. Instead, extend the client area over
  // the whole window rect. Edge resizing is provided by invisible Dart
  // handles along the window edges (window_manager.startResizing),
  // since the Flutter child view covers the borders and native
  // WM_NCHITTEST resizing is unreachable there.
  //
  // Guard: never intercept while a maximize transition is in flight.
  // IsZoomed lags the transition, so a proposed rect at least monitor-
  // sized means "becoming maximized" — returning 0 there corrupts the
  // client calculation mid-transition (window stuck/hung in the sizing
  // loop). Those messages keep the plugin's maximized handling.
  if (message == WM_NCCALCSIZE && wparam && !IsZoomed(hwnd)) {
    auto* sz = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
    HMONITOR monitor = MonitorFromRect(&sz->rgrc[0], MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{sizeof(info)};
    if (monitor && GetMonitorInfoW(monitor, &info)) {
      const long monitor_w = info.rcMonitor.right - info.rcMonitor.left;
      const long monitor_h = info.rcMonitor.bottom - info.rcMonitor.top;
      const long proposed_w = sz->rgrc[0].right - sz->rgrc[0].left;
      const long proposed_h = sz->rgrc[0].bottom - sz->rgrc[0].top;
      if (proposed_w >= monitor_w || proposed_h >= monitor_h) {
        // Maximize-size proposed rect: delegate to the plugin.
      } else {
        return 0;
      }
    } else {
      return 0;
    }
  }

  if (message == WM_ENTERSIZEMOVE) {
    in_sizing_loop_ = true;
    has_pending_size_ = false;
    // Allow the first child resize of this drag immediately.
    last_child_resize_ =
        std::chrono::steady_clock::now() - std::chrono::milliseconds(1000);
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

  // Throttle child resizes during interactive sizing loops: every
  // WM_SIZE otherwise recreates the engine surface, and consecutive
  // drags escalate into multi-second hangs (the button-up message
  // queues behind the reallocations; GPU surface pressure builds per
  // drag) and eventually engine crashes. The child still follows the
  // drag live — at most one resize per 80ms — and the final size is
  // applied on WM_EXITSIZEMOVE below. (Fully deferring until drag end
  // made content appear hidden/clipped mid-drag, since the OS frame
  // shrank/grew around a stale-size surface.)
  if (message == WM_SIZE && in_sizing_loop_ && wparam != SIZE_MINIMIZED) {
    const auto now = std::chrono::steady_clock::now();
    if (now - last_child_resize_ >= std::chrono::milliseconds(80)) {
      last_child_resize_ = now;
      has_pending_size_ = false;
      // Fall through: the base handler resizes the child now.
    } else {
      pending_size_ = {LOWORD(lparam), HIWORD(lparam)};
      has_pending_size_ = true;
      return 0;
    }
  }
  if (message == WM_EXITSIZEMOVE && in_sizing_loop_) {
    in_sizing_loop_ = false;
    if (flutter_controller_ && flutter_controller_->view()) {
      HWND child = flutter_controller_->view()->GetNativeWindow();
      if (child) {
        if (has_pending_size_) {
          has_pending_size_ = false;
          MoveWindow(child, 0, 0, pending_size_.cx, pending_size_.cy, TRUE);
        }
        // Restore keyboard focus to the Flutter view after the modal
        // sizing loop (without it, keyboard input can silently stop
        // reaching the engine until the next click).
        SetFocus(child);
      }
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
