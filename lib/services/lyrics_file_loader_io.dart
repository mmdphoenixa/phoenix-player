import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// On IO platforms lyrics can be written next to the audio file.
const bool supportsLyricsFileWriting = true;

/// Hard cap for a lyrics sidecar: real .lrc/.txt files are a few KB,
/// so anything past this is treated as unreadable instead of being
/// loaded whole into memory (and parsed line-by-line) on the UI
/// isolate. Guards against stray huge files sitting next to audio.
const int maxLyricsFileBytes = 2 * 1024 * 1024;

/// Reads [path] as text, tolerating non-UTF-8 lyric files (common for
/// older .lrc files encoded in Latin-1 / Windows-1252).
Future<String?> readTextFileImpl(String path) async {
  final file = File(path);
  try {
    if (!await file.exists()) return null;
    if (await file.length() > maxLyricsFileBytes) return null;
    final bytes = await file.readAsBytes();
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  } catch (_) {
    return null;
  }
}

/// Writes [contents] (UTF-8) to the `.lrc` sidecar for [audioPath] — the
/// same `<basename>.lrc` path `LyricsService.loadForSong` looks up first.
/// Creates the parent directory if needed and overwrites any existing
/// sidecar. Throws on IO failure so callers can surface an error.
Future<void> writeLyricsForSong(String audioPath, String contents) async {
  final target = File(p.setExtension(audioPath, '.lrc'));
  final parent = target.parent;
  if (parent.path.isNotEmpty) {
    await parent.create(recursive: true);
  }
  await target.writeAsString(contents, encoding: utf8, flush: true);
}

/// Deletes the `.lrc` and `.txt` sidecars for [audioPath] if present.
Future<void> deleteLyricsSidecars(String audioPath) async {
  for (final ext in ['.lrc', '.txt']) {
    final file = File(p.setExtension(audioPath, ext));
    if (await file.exists()) {
      await file.delete();
    }
  }
}
