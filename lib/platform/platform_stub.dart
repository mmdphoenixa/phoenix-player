// Platform stub for web - no-op implementations
import 'dart:async';
import 'dart:ui' as ui;

bool tryAcquireSingleInstance() => true;

Future<void> initWindowManager({
  ui.Size size = const ui.Size(1280, 720),
  ui.Size minimumSize = const ui.Size(900, 560),
  ui.Color backgroundColor = const ui.Color(0xFF101613),
  ui.Offset? position,
}) async {}

Future<({double x, double y, double w, double h, bool maximized})?>
getWindowBounds() async => null;

Future<void> installWindowStateHook({
  required void Function() onResized,
  required void Function() onMoved,
  required void Function(bool maximized) onMaximizeChanged,
}) async {}

Future<void> setWindowBackgroundColor(ui.Color color) async {}

Future<void> setWindowSize(double width, double height) async {}

Future<void> setWindowMinSize(double width, double height) async {}

Future<void> centerWindow() async {}

Future<void> setWindowTitle(String title) async {}

Future<void> maximizeWindow() async {}

Future<void> minimizeWindow() async {}

Future<void> unmaximizeWindow() async {}

Future<bool> isWindowMaximized() async => false;

Future<void> setAlwaysOnTop(bool value) async {}

Future<void> startWindowResize(String edge) async {}

Future<void> startWindowDrag() async {}

Future<void> openExternalUrl(String url) async {}

Future<void> closeWindow() async {}

Future<void> installWindowCloseHook(void Function() onClose) async {}
