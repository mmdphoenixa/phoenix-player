// Windows platform implementation
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

Future<void> initWindowManager({
  ui.Size size = const ui.Size(1280, 720),
  ui.Size minimumSize = const ui.Size(900, 560),
  Color backgroundColor = const Color(0xFF101613),
}) async {
  await windowManager.ensureInitialized();
  WindowOptions windowOptions = WindowOptions(
    size: size,
    minimumSize: minimumSize,
    center: true,
    // Solid window background (theme bgMain passed from main): a
    // transparent window forces DWM alpha compositing for the whole
    // surface, which visibly costs scroll/resize smoothness on some
    // GPUs (especially integrated graphics). The Scaffold paints the
    // same colour opaquely anyway, so nothing visual changes.
    backgroundColor: backgroundColor,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

/// Repaints the native window background (the area outside the Flutter
/// surface: resize frame). Must follow theme/accent changes, otherwise
/// a visible old-color frame appears around the window in windowed mode.
Future<void> setWindowBackgroundColor(Color color) async {
  try {
    await windowManager.setBackgroundColor(color);
  } catch (_) {
    // Best-effort cosmetic sync; ignore missing-plugin/platform errors.
  }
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

/// Starts an interactive resize from [edge] ('left', 'topLeft', ...),
/// used by the Dart resize handles along the window borders (the client
/// area extends over the whole window, so native border hit-testing
/// never reaches the edges — see flutter_window.cpp).
Future<void> startWindowResize(String edge) async {
  try {
    await windowManager.startResizing(ResizeEdge.values.byName(edge));
  } catch (_) {
    // Best-effort (e.g. maximized window): nothing to do.
  }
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
