// Windows platform implementation
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

Future<void> initWindowManager({
  ui.Size size = const ui.Size(1280, 720),
  ui.Size minimumSize = const ui.Size(900, 560),
  Color backgroundColor = const Color(0xFF101613),
  ui.Offset? position,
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
    if (position != null) {
      // Restore the saved top-left only when it lands on the primary
      // display (window_manager 0.4 has no display enumeration; a
      // position from an unplugged secondary monitor would strand the
      // window off-screen — fall back to the centered default then).
      try {
        final view = ui.PlatformDispatcher.instance.views.first;
        final screen = view.physicalSize / view.devicePixelRatio;
        final onScreen =
            position.dx > -1100 &&
            position.dx < screen.width - 120 &&
            position.dy >= 0 &&
            position.dy < screen.height - 50;
        if (onScreen) {
          await windowManager.setPosition(position);
        }
      } catch (_) {
        // Keep the centered default.
      }
    }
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
    // A maximized window cannot be resized; the plugin's Undock would
    // abruptly unmaximize mid-drag. Ignore edge handles while maximized.
    if (await windowManager.isMaximized()) return;
    await windowManager.startResizing(ResizeEdge.values.byName(edge));
  } catch (_) {
    // Best-effort: nothing to do.
  }
}

/// Current window bounds, or null when unavailable (tests/web).
Future<({double x, double y, double w, double h, bool maximized})?>
getWindowBounds() async {
  try {
    final size = await windowManager.getSize();
    final pos = await windowManager.getPosition();
    final maximized = await windowManager.isMaximized();
    return (
      x: pos.dx,
      y: pos.dy,
      w: size.width,
      h: size.height,
      maximized: maximized,
    );
  } catch (_) {
    return null;
  }
}

/// Registers window move/resize/maximize callbacks (used to persist the
/// last windowed bounds). Registration is app-lifetime; no removal.
Future<void> installWindowStateHook({
  required void Function() onResized,
  required void Function() onMoved,
  required void Function(bool maximized) onMaximizeChanged,
}) async {
  windowManager.addListener(
    _WindowStateHook(onResized, onMoved, onMaximizeChanged),
  );
}

class _WindowStateHook with WindowListener {
  _WindowStateHook(this._onResized, this._onMoved, this._onMaximizeChanged);

  final void Function() _onResized;
  final void Function() _onMoved;
  final void Function(bool maximized) _onMaximizeChanged;

  @override
  void onWindowResized() => _onResized();

  @override
  void onWindowMoved() => _onMoved();

  @override
  void onWindowMaximize() => _onMaximizeChanged(true);

  @override
  void onWindowUnmaximize() => _onMaximizeChanged(false);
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
