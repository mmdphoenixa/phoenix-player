#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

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

  // Deferred child resizing during interactive window drags: engine
  // surface reallocations on every WM_SIZE of a drag are the dominant
  // resize cost (and escalate into hangs/crashes on consecutive
  // drags), so during a sizing loop the child keeps its size and is
  // resized once with the final size when the drag ends.
  bool in_sizing_loop_ = false;
  bool has_pending_size_ = false;
  SIZE pending_size_{0, 0};
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
