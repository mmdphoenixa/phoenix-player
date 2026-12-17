// Windows platform implementation
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

Future<void> initWindowManager({
  ui.Size size = const ui.Size(1280, 720),
  ui.Size minimumSize = const ui.Size(900, 560),
}) async {
  await windowManager.ensureInitialized();
  WindowOptions windowOptions = WindowOptions(
    size: size,
    minimumSize: minimumSize,
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

Future<void> setWindowSize(double width, double height) async {
  await windowManager.setSize(ui.Size(width, height));
}

Future<void> setWindowMinSize(double width, double height) async {
  await windowManager.setMinimumSize(ui.Size(width, height));
}

Future<void> centerWindow() async {
  await windowManager.center();
}

Future<void> setWindowTitle(String title) async {
  await windowManager.setTitle(title);
}

Future<void> maximizeWindow() async {
  await windowManager.maximize();
}

Future<void> minimizeWindow() async {
  await windowManager.minimize();
}

Future<void> unmaximizeWindow() async {
  await windowManager.unmaximize();
}

Future<bool> isWindowMaximized() async {
  return await windowManager.isMaximized();
}

Future<void> setAlwaysOnTop(bool value) async {
  await windowManager.setAlwaysOnTop(value);
}

Future<void> startWindowDrag() async {
  await windowManager.startDragging();
}

Future<void> closeWindow() async {
  await windowManager.close();
}

/// Intercepts the native window-close event, runs [onClose] (disarming the
/// crash watchdog), and then really destroys the window. Interception is
/// required because otherwise Windows tears the window down before Dart gets
/// a chance to clean up, which would look like a crash to the watchdog.
Future<void> installWindowCloseHook(VoidCallback onClose) async {
  await windowManager.setPreventClose(true);
  windowManager.addListener(_WindowCloseHook(onClose));
}

class _WindowCloseHook with WindowListener {
  _WindowCloseHook(this.onClose);

  final VoidCallback onClose;

  @override
  void onWindowClose() {
    try {
      onClose();
    } finally {
      unawaited(windowManager.destroy());
    }
  }
}
