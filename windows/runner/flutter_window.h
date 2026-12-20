#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <chrono>
#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Throttled child resizing during interactive window drags: engine
  // surface reallocations on every WM_SIZE of a drag are the dominant
  // resize cost (and escalate into hangs/crashes on consecutive
  // drags), so during a sizing loop the child is resized live but at
  // most every ~80ms, with the final size applied once when the drag
  // ends. (Fully deferring until drag end was tried first: the OS
  // frame moved live while the Flutter surface kept its old size, so
  // content appeared hidden/clipped mid-drag.)
  bool in_sizing_loop_ = false;
  bool has_pending_size_ = false;
  SIZE pending_size_{0, 0};
  std::chrono::steady_clock::time_point last_child_resize_{};
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
