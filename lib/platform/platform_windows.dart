// Windows platform implementation
import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// Single-instance guard: acquires a named system mutex. Returns
/// false when another Phoenix Player instance already owns it (that
/// instance is brought to the foreground instead). Fail-open (true)
/// if anything goes wrong with the FFI calls.
bool tryAcquireSingleInstance() {
  try {
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final msvcrt = ffi.DynamicLibrary.open('msvcrt.dll');
    final malloc = msvcrt
        .lookupFunction<
          ffi.Pointer<ffi.Void> Function(ffi.IntPtr),
          ffi.Pointer<ffi.Void> Function(int)
        >('malloc');
    final free = msvcrt
        .lookupFunction<
          ffi.Void Function(ffi.Pointer<ffi.Void>),
          void Function(ffi.Pointer<ffi.Void>)
        >('free');
    final createMutexW = kernel32
        .lookupFunction<
          ffi.Pointer<ffi.Void> Function(
            ffi.Pointer<ffi.Void>,
            ffi.Int32,
            ffi.Pointer<ffi.Uint16>,
          ),
          ffi.Pointer<ffi.Void> Function(
            ffi.Pointer<ffi.Void>,
            int,
            ffi.Pointer<ffi.Uint16>,
          )
        >('CreateMutexW');
    final getLastError = kernel32
        .lookupFunction<ffi.Uint32 Function(), int Function()>('GetLastError');

    ffi.Pointer<ffi.Uint16> utf16(String s) {
      final ptr = malloc((s.length + 1) * 2).cast<ffi.Uint16>();
      for (var i = 0; i < s.length; i++) {
        ptr[i] = s.codeUnitAt(i);
      }
      ptr[s.length] = 0;
      return ptr;
    }

    // Local\ namespace: Global\ requires a privilege standard users
    // don't have (creation fails and every instance would proceed).
    final namePtr = utf16(r'Local\PhoenixPlayerSingleInstance');
    try {
      // The handle is intentionally leaked: the OS releases the mutex
      // when this process exits.
      createMutexW(ffi.nullptr, 0, namePtr);
      if (getLastError() != 183) {
        return true; // ERROR_ALREADY_EXISTS = 183
      }
    } finally {
      free(namePtr.cast());
    }

    // Already running: bring the existing window forward. (Window
    // functions live in user32.dll, not kernel32 — looking them up on
    // the wrong DLL throws and the fail-open catch would let a second
    // instance run.)
    final user32 = ffi.DynamicLibrary.open('user32.dll');
    final findWindowW = user32
        .lookupFunction<
          ffi.Pointer<ffi.Void> Function(
            ffi.Pointer<ffi.Uint16>,
            ffi.Pointer<ffi.Uint16>,
          ),
          ffi.Pointer<ffi.Void> Function(
            ffi.Pointer<ffi.Uint16>,
            ffi.Pointer<ffi.Uint16>,
          )
        >('FindWindowW');
    final isIconic = user32
        .lookupFunction<
          ffi.Bool Function(ffi.Pointer<ffi.Void>),
          bool Function(ffi.Pointer<ffi.Void>)
        >('IsIconic');
    final showWindow = user32
        .lookupFunction<
          ffi.Bool Function(ffi.Pointer<ffi.Void>, ffi.Int32),
          bool Function(ffi.Pointer<ffi.Void>, int)
        >('ShowWindow');
    final setForegroundWindow = user32
        .lookupFunction<
          ffi.Bool Function(ffi.Pointer<ffi.Void>),
          bool Function(ffi.Pointer<ffi.Void>)
        >('SetForegroundWindow');

    final titlePtr = utf16('Phoenix Player');
    try {
      final hwnd = findWindowW(ffi.nullptr, titlePtr);
      if (hwnd != ffi.nullptr) {
        if (isIconic(hwnd)) showWindow(hwnd, 9); // SW_RESTORE
        setForegroundWindow(hwnd);
      }
    } finally {
      free(titlePtr.cast());
    }
    return false;
  } catch (_) {
    return true;
  }
}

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

/// Opens [url] in the user's default browser via ShellExecuteW.
/// Best-effort: failures are swallowed (no browser association, FFI
/// unavailable) rather than surfacing an error for a social link tap.
Future<void> openExternalUrl(String url) async {
  try {
    final shell32 = ffi.DynamicLibrary.open('shell32.dll');
    final msvcrt = ffi.DynamicLibrary.open('msvcrt.dll');
    final malloc = msvcrt
        .lookupFunction<
          ffi.Pointer<ffi.Void> Function(ffi.IntPtr),
          ffi.Pointer<ffi.Void> Function(int)
        >('malloc');
    final free = msvcrt
        .lookupFunction<
          ffi.Void Function(ffi.Pointer<ffi.Void>),
          void Function(ffi.Pointer<ffi.Void>)
        >('free');
    final shellExecuteW = shell32
        .lookupFunction<
          ffi.IntPtr Function(
            ffi.Pointer<ffi.Void>,
            ffi.Pointer<ffi.Uint16>,
            ffi.Pointer<ffi.Uint16>,
            ffi.Pointer<ffi.Void>,
            ffi.Pointer<ffi.Void>,
            ffi.Int32,
          ),
          int Function(
            ffi.Pointer<ffi.Void>,
            ffi.Pointer<ffi.Uint16>,
            ffi.Pointer<ffi.Uint16>,
            ffi.Pointer<ffi.Void>,
            ffi.Pointer<ffi.Void>,
            int,
          )
        >('ShellExecuteW');

    ffi.Pointer<ffi.Uint16> utf16(String s) {
      final ptr = malloc((s.length + 1) * 2).cast<ffi.Uint16>();
      for (var i = 0; i < s.length; i++) {
        ptr[i] = s.codeUnitAt(i);
      }
      ptr[s.length] = 0;
      return ptr;
    }

    final operation = utf16('open');
    final file = utf16(url);
    try {
      // SW_SHOW = 5. Return value > 32 means success; ignored here.
      shellExecuteW(ffi.nullptr, operation, file, ffi.nullptr, ffi.nullptr, 5);
    } finally {
      free(operation.cast<ffi.Void>());
      free(file.cast<ffi.Void>());
    }
  } catch (_) {
    // Best-effort: a social link must never crash the settings page.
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
  try {
    await windowManager.startDragging();
  } catch (_) {
    // Best-effort (e.g. no window manager in tests/web hosts).
  }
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
