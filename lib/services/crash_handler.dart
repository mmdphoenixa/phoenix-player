import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

// The error handlers are stored as fields (not methods) so the identity
// checks in [_installErrorHandlers] are reliable.
// ignore_for_file: prefer_function_declarations_over_variables

/// Records uncaught errors to an in-memory ring buffer and a log file.
///
/// This handler deliberately does NOT restart or relaunch the app: an
/// earlier watchdog design spawned a detached PowerShell process that
/// could flash a console window on launch and delayed shutdown. The
/// handler now only observes and records — the app always exits
/// promptly and cleanly when the user closes it.
///
/// Nothing in this class may throw into the app: every I/O operation and
/// error-handler installation is wrapped in try/catch and silently
/// no-ops on failure or on unsupported platforms (web).
class CrashHandler {
  CrashHandler._();

  /// Isolated instance for tests; does not affect the [instance] singleton.
  @visibleForTesting
  factory CrashHandler.forTesting() => CrashHandler._();

  static final CrashHandler _instance = CrashHandler._();

  /// The shared singleton used by the app.
  static CrashHandler get instance => _instance;

  /// Maximum number of entries kept in [recentErrors].
  static const int maxRecentErrors = 20;

  /// Maximum size of the on-disk log before it rotates to `<log>.old`
  /// (the previous `.old` is replaced). The log used to grow without
  /// bound for the lifetime of the install, and every append paid a
  /// forced disk flush on the UI isolate — costly exactly when the app
  /// is already erroring (e.g. an error storm during playback).
  static const int maxLogBytes = 1024 * 1024;

  String? _trackedLogPath;
  int _knownLogSize = 0;

  static const String _logFolderName = 'phoenix_player';
  static const String _logFileName = 'crash.log';

  final List<String> _recentErrors = <String>[];

  bool _running = false;

  void Function(FlutterErrorDetails)? _previousFlutterErrorHandler;
  bool Function(Object error, StackTrace stack)? _previousPlatformErrorHandler;

  late final void Function(FlutterErrorDetails) _flutterErrorHandler =
      (FlutterErrorDetails details) {
        try {
          record(details.exception, details.stack ?? StackTrace.current);
        } catch (_) {
          // Never let the handler itself throw.
        }
        try {
          _previousFlutterErrorHandler?.call(details);
        } catch (_) {
          // Chaining is best-effort only.
        }
      };

  late final bool Function(Object error, StackTrace stack)
  _platformErrorHandler = (Object error, StackTrace stack) {
    try {
      record(error, stack);
    } catch (_) {
      // Never let the handler itself throw.
    }
    try {
      return _previousPlatformErrorHandler?.call(error, stack) ?? true;
    } catch (_) {
      return true;
    }
  };

  /// Test injection point. When non-null, [logFilePath] returns this
  /// path instead of the default under the system temp folder. Tests
  /// should reset it to `null` afterwards (see `crash_handler_test.dart`).
  @visibleForTesting
  String? logFilePathOverride;

  /// The last [maxRecentErrors] recorded errors, oldest first, each as
  /// `<iso-timestamp> | <error>` plus the stack trace when available.
  List<String> get recentErrors => List.unmodifiable(_recentErrors);

  /// Whether [start] is currently active.
  bool get isRunning => _running;

  String? get logFilePath => logFilePathOverride ?? _defaultPath(_logFileName);

  String? _defaultPath(String fileName) {
    if (kIsWeb) return null;
    try {
      final sep = Platform.pathSeparator;
      return '${Directory.systemTemp.path}$sep$_logFolderName$sep$fileName';
    } catch (_) {
      return null;
    }
  }

  /// Runs [body] inside `runZonedGuarded`, installing the [FlutterError]
  /// and `PlatformDispatcher` error handlers on the shared [instance].
  ///
  /// Errors thrown by [body] (synchronously or asynchronously) and any
  /// other uncaught zone errors are recorded via [record] and swallowed,
  /// so a startup failure completes normally instead of propagating out
  /// of `main`.
  static Future<void> runGuarded(Future<void> Function() body) async {
    final handler = instance;
    handler._installErrorHandlers();
    await runZonedGuarded<Future<void>>(
      () async {
        try {
          await body();
        } catch (error, stack) {
          // Errors from a returned future surface here rather than in the
          // zone handler; record them exactly once, here.
          handler.record(error, stack);
        }
      },
      (Object error, StackTrace stack) {
        handler.record(error, stack);
      },
    );
  }

  /// Installs (once, or again after the framework replaced ours) the
  /// Flutter and platform error handlers, chaining to the previous ones.
  void _installErrorHandlers() {
    try {
      final current = FlutterError.onError;
      if (!identical(current, _flutterErrorHandler)) {
        _previousFlutterErrorHandler = current;
        FlutterError.onError = _flutterErrorHandler;
      }
    } catch (_) {
      // FlutterError unavailable in this context; ignore.
    }
    try {
      final dispatcher = ui.PlatformDispatcher.instance;
      final current = dispatcher.onError;
      if (!identical(current, _platformErrorHandler)) {
        _previousPlatformErrorHandler = current;
        dispatcher.onError = _platformErrorHandler;
      }
    } catch (_) {
      // PlatformDispatcher unavailable in this context; ignore.
    }
  }

  /// Records [error] (with optional [stack]) to [recentErrors], to
  /// `debugPrint`, and (best-effort, synchronously) to the log file.
  ///
  /// Never throws.
  void record(Object error, [StackTrace? stack]) {
    try {
      final entry = StringBuffer(
        '${DateTime.now().toIso8601String()} | $error',
      );
      if (stack != null) {
        entry.write('\n$stack');
      }
      final text = entry.toString();

      _recentErrors.add(text);
      while (_recentErrors.length > maxRecentErrors) {
        _recentErrors.removeAt(0);
      }

      debugPrint(text);
      _appendToLogFile(text);
    } catch (_) {
      // Recording must never crash the app.
    }
  }

  /// Clears the in-memory [recentErrors] ring buffer (tests/UI reset).
  @visibleForTesting
  void clearRecentErrors() {
    _recentErrors.clear();
  }

  void _appendToLogFile(String text) {
    try {
      final path = logFilePath;
      if (path == null) return;
      // Ensure the parent directory and learn the current size once
      // per path, instead of stat-ing the filesystem on every error.
      if (_trackedLogPath != path) {
        _trackedLogPath = path;
        _ensureParentDirectory(path);
        final file = File(path);
        _knownLogSize = file.existsSync() ? file.lengthSync() : 0;
      }
      final line = '$text\n';
      final lineBytes = utf8.encode(line).length;
      if (_knownLogSize + lineBytes > maxLogBytes) {
        _rotateLogFile(path);
      }
      // No flush: forcing data to disk per error is the expensive part
      // (and pointless for a best-effort crash log); the OS still makes
      // appended data readable by other processes immediately.
      File(path).writeAsStringSync(line, mode: FileMode.append);
      _knownLogSize += lineBytes;
    } catch (_) {
      // Log I/O is best-effort.
    }
  }

  /// Moves the current log to `<path>.old` (replacing any previous one)
  /// so the active log stays bounded. Best-effort: on failure the
  /// tracked size resets and the next append starts a fresh file.
  void _rotateLogFile(String path) {
    try {
      final file = File(path);
      final backup = File('$path.old');
      if (backup.existsSync()) backup.deleteSync();
      if (file.existsSync()) file.renameSync(backup.path);
    } catch (_) {
      try {
        File(path).writeAsStringSync('', flush: false);
      } catch (_) {
        // Nothing more can be done; the append below retries.
      }
    }
    _knownLogSize = 0;
  }

  void _ensureParentDirectory(String path) {
    try {
      final parent = File(path).parent;
      if (!parent.existsSync()) {
        parent.createSync(recursive: true);
      }
    } catch (_) {
      // Subsequent file writes are individually guarded too.
    }
  }

  /// Installs the error handlers. Idempotent and never throws. Spawns
  /// no helper processes and writes no watchdog files.
  ///
  /// Call after `WidgetsFlutterBinding.ensureInitialized()` so the
  /// handlers are installed after the binding set its own (it is then
  /// chained to as the previous handler).
  void start() {
    if (_running) return;
    _running = true;
    try {
      _installErrorHandlers();
    } catch (_) {}
  }

  /// Marks the handler stopped. Safe to call multiple times; never
  /// throws. There is no heartbeat timer or watchdog to clean up.
  void stop() {
    _running = false;
  }
}
