// Platform stub for web - no-op implementations
import 'dart:async';
import 'dart:ui' as ui;

Future<void> initWindowManager({
  ui.Size size = const ui.Size(1280, 720),
  ui.Size minimumSize = const ui.Size(900, 560),
}) async {}

Future<void> setWindowSize(double width, double height) async {}

Future<void> setWindowMinSize(double width, double height) async {}

Future<void> centerWindow() async {}

Future<void> setWindowTitle(String title) async {}

Future<void> maximizeWindow() async {}

Future<void> minimizeWindow() async {}

Future<void> unmaximizeWindow() async {}

Future<bool> isWindowMaximized() async => false;

Future<void> setAlwaysOnTop(bool value) async {}

Future<void> startWindowDrag() async {}

Future<void> closeWindow() async {}

Future<void> installWindowCloseHook(void Function() onClose) async {}
