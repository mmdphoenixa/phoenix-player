import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/crash_handler.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('phoenix_crash_test_');
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {
      // Best-effort cleanup of the scratch directory.
    }
  });

  /// Isolated handler with its log injected into [tempDir].
  CrashHandler makeHandler() {
    final handler = CrashHandler.forTesting();
    handler.logFilePathOverride = '${tempDir.path}/crash.log';
    return handler;
  }

  test('record() captures into recentErrors and appends to the log file', () {
    final handler = makeHandler();
    final logPath = handler.logFilePath!;

    handler.record(StateError('boom-record'), StackTrace.current);

    expect(handler.recentErrors, hasLength(1));
    expect(handler.recentErrors.single, contains('boom-record'));
    expect(handler.recentErrors.single, contains('|'));

    final logFile = File(logPath);
    expect(logFile.existsSync(), isTrue);
    expect(logFile.readAsStringSync(), contains('boom-record'));
  });

  test('recentErrors is a ring buffer capped at 20 entries', () {
    final handler = makeHandler();

    for (var i = 0; i < 25; i++) {
      handler.record(StateError('ring-error-$i'));
    }

    expect(handler.recentErrors, hasLength(CrashHandler.maxRecentErrors));
    expect(handler.recentErrors.first, contains('ring-error-5'));
    expect(handler.recentErrors.last, contains('ring-error-24'));
    expect(handler.recentErrors.join('\n'), isNot(contains('ring-error-4')));
  });

  test('runGuarded() captures a thrown error and completes normally', () async {
    final handler = CrashHandler.instance;
    final logPath = '${tempDir.path}/crash.log';
    handler.clearRecentErrors();
    handler.logFilePathOverride = logPath;
    addTearDown(() {
      handler.logFilePathOverride = null;
      handler.clearRecentErrors();
    });

    var bodyRan = false;
    await CrashHandler.runGuarded(() async {
      bodyRan = true;
      throw StateError('boom-guarded');
    });

    expect(bodyRan, isTrue);
    expect(
      handler.recentErrors.any((e) => e.contains('boom-guarded')),
      isTrue,
      reason: 'runGuarded should record the thrown error',
    );

    final logFile = File(logPath);
    expect(logFile.existsSync(), isTrue);
    expect(logFile.readAsStringSync(), contains('boom-guarded'));
  });

  test('log rotates past maxLogBytes instead of growing unbounded', () {
    final handler = makeHandler();
    final logPath = handler.logFilePath!;
    final logFile = File(logPath);
    // Pre-fill an oversized log with a recognizable marker.
    logFile.writeAsStringSync('OLD-CRASH-MARKER\n' * 200000);

    handler.record(StateError('fresh-error-after-rotation'));

    expect(logFile.readAsStringSync(), contains('fresh-error-after-rotation'));
    expect(logFile.lengthSync(), lessThan(CrashHandler.maxLogBytes));
    final backup = File('$logPath.old');
    expect(backup.existsSync(), isTrue);
    expect(backup.readAsStringSync(), contains('OLD-CRASH-MARKER'));
  });

  test('start() spawns nothing and writes no watchdog files', () {
    final handler = makeHandler();
    addTearDown(handler.stop);

    handler.start();
    handler.start(); // Idempotent: second call is a no-op.

    expect(handler.isRunning, isTrue);
    // The restart/watchdog feature was removed: start() must not create
    // arm/heartbeat/script files (or any helper process).
    expect(tempDir.listSync(), isEmpty);

    handler.stop();
    handler.stop(); // Safe to call multiple times.

    expect(handler.isRunning, isFalse);
    expect(tempDir.listSync(), isEmpty);
  });
}
