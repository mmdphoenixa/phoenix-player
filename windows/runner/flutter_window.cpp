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
  // WM_NCHITTEST resizing is unreachable there. Maximized windows keep
  // the plugin's handling (there the client area must track the
  // monitor work area).
  if (message == WM_NCCALCSIZE && wparam && !IsZoomed(hwnd)) {
    return 0;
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
