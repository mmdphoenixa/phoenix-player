import 'package:path/path.dart' as p;

import '../data/library.dart';
import 'lyrics_file_loader.dart';

/// Parsed lyrics for a track: either synced (LRC timestamps) or plain text.
class LyricsData {
  const LyricsData({
    required this.lines,
    required this.synced,
    this.sourceLabel,
    this.rawText,
  });

  final List<LyricLine> lines;
  final bool synced;

  /// Where the lyrics came from, e.g. a sidecar `.lrc` file name.
  final String? sourceLabel;

  /// The raw file text these lines were parsed from (line endings
  /// normalized to `\n`), when available. Lets the lyrics editor reopen a
  /// synced `.lrc` verbatim — metadata tags and timestamps included —
  /// instead of a reconstruction. Null for hand-built instances.
  final String? rawText;

  bool get isEmpty => lines.isEmpty;
}

/// Loads and parses lyrics for [Song]s.
///
/// Resolution order for a local file track:
///   1. `<name>.lrc` next to the audio file (synced if it has timestamps)
///   2. `<name>.txt` next to the audio file (plain text)
///   3. `null` — the UI shows an empty state instead of invented lyrics
class LyricsService {
  const LyricsService._();

  /// Sidecar candidates for [audioPath], most specific first.
  static List<String> sidecarCandidates(String audioPath) => [
    p.setExtension(audioPath, '.lrc'),
    p.setExtension(audioPath, '.txt'),
  ];

  /// Whether a `.lrc` sidecar can be written next to the audio file on
  /// this platform (false on web, where there is no local filesystem).
  static const bool canWriteLyricsFiles = supportsLyricsFileWriting;

  /// The local audio path [song]'s sidecars live next to: its file path,
  /// or its id when the id itself is a scanned file path. Null for
  /// demo/unsaved tracks that have no file on disk.
  static String? audioPathForSong(Song song) =>
      song.filePath ?? _pathFromId(song.id);

  /// The `.lrc` path [saveLyricsForSong] writes to for [song] — the first
  /// candidate [loadForSong] looks up. Null when [song] has no local path.
  static String? lyricsFilePathForSong(Song song) {
    final path = audioPathForSong(song);
    if (path == null || path.isEmpty) return null;
    return p.setExtension(path, '.lrc');
  }

  /// Loads lyrics for [song], or `null` when none are available.
  static Future<LyricsData?> loadForSong(Song song) async {
    final path = audioPathForSong(song);
    if (path != null && path.isNotEmpty) {
      for (final candidate in sidecarCandidates(path)) {
        final raw = await readTextFileImpl(candidate);
        if (raw == null) continue;
        final parsed = parseLyrics(raw);
        if (parsed.isEmpty) continue;
        return LyricsData(
          lines: parsed.lines,
          synced: parsed.synced,
          sourceLabel: p.basename(candidate),
          rawText: parsed.rawText,
        );
      }
      return null;
    }

    return null;
  }

  /// Saves [contents] as the `.lrc` sidecar for [song], next to its audio
  /// file (overwriting any existing sidecar), so the next [loadForSong]
  /// returns it. Line endings are normalized to `\n` with a trailing
  /// newline. Throws [ArgumentError] for empty text, [StateError] when
  /// [song] has no local audio path, and [UnsupportedError] on platforms
  /// without a writable local filesystem (web).
  static Future<void> saveLyricsForSong(Song song, String contents) async {
    if (contents.trim().isEmpty) {
      throw ArgumentError('Lyrics text is empty.');
    }
    final path = audioPathForSong(song);
    if (path == null || path.isEmpty) {
      throw StateError(
        'Lyrics can only be saved for tracks with a local audio file.',
      );
    }
    if (!canWriteLyricsFiles) {
      throw UnsupportedError(
        'Saving lyrics next to the audio file is not supported on web.',
      );
    }
    final normalized = contents.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final toWrite = normalized.endsWith('\n') ? normalized : '$normalized\n';
    await writeLyricsForSong(path, toWrite);
  }

  /// Deletes the `.lrc`/`.txt` sidecars for [song] so the next
  /// [loadForSong] finds nothing. Throws [StateError] when the song has
  /// no local audio path and [UnsupportedError] on web.
  static Future<void> deleteLyricsForSong(Song song) async {
    final path = audioPathForSong(song);
    if (path == null || path.isEmpty) {
      throw StateError(
        'Lyrics can only be deleted for tracks with a local audio file.',
      );
    }
    if (!canWriteLyricsFiles) {
      throw UnsupportedError(
        'Deleting lyrics next to the audio file is not supported on web.',
      );
    }
    await deleteLyricsSidecars(path);
  }

  /// Formats [time] as an LRC timestamp (`[mm:ss.xx]`), for the editor's
  /// insert-at-current-position helper.
  static String formatTimestamp(Duration time) {
    final t = time.isNegative ? Duration.zero : time;
    final minutes = t.inMinutes.toString().padLeft(2, '0');
    final seconds = t.inSeconds.remainder(60).toString().padLeft(2, '0');
    final centiseconds = (t.inMilliseconds.remainder(1000) ~/ 10)
        .toString()
        .padLeft(2, '0');
    return '[$minutes:$seconds.$centiseconds]';
  }

  /// The text pre-filled in the lyrics editor for [data]: the raw file
  /// text when available, otherwise the parsed lines — re-timestamped as
  /// `[mm:ss.xx]text` for synced lyrics so the user can tweak them, plain
  /// lines otherwise. Empty for null/empty data.
  static String editableTextFor(LyricsData? data) {
    if (data == null || data.isEmpty) return '';
    final raw = data.rawText;
    if (raw != null && raw.trim().isNotEmpty) return raw;
    if (!data.synced) {
      return data.lines.map((line) => line.text).join('\n');
    }
    return data.lines
        .map((line) {
          final minutes = line.time.inMinutes.toString().padLeft(2, '0');
          final seconds = (line.time.inSeconds.remainder(60))
              .toString()
              .padLeft(2, '0');
          final centiseconds = (line.time.inMilliseconds.remainder(1000) ~/ 10)
              .toString()
              .padLeft(2, '0');
          return '[$minutes:$seconds.$centiseconds]${line.text}';
        })
        .join('\n');
  }

  /// Scanned songs use their file path as the id (see LibraryScanner);
  /// accept that as a path so older Song objects still resolve sidecars.
  static String? _pathFromId(String id) {
    final lower = id.toLowerCase();
    const exts = ['.mp3', '.flac', '.wav', '.ogg', '.m4a', '.aac', '.opus'];
    for (final ext in exts) {
      if (lower.endsWith(ext)) return id;
    }
    return null;
  }

  static final _timestamp = RegExp(r'^(\d+):([0-5]?\d)(?:[.:](\d{1,3}))?$');
  static final _metadata = RegExp(r'^[A-Za-z#][A-Za-z0-9#]*\s*:');
  static final _offsetTag = RegExp(
    r'\[\s*offset\s*:\s*([+-]?\d+)\s*\]',
    caseSensitive: false,
  );

  /// Parses [raw] LRC / plain-text lyrics.
  ///
  /// Tolerates imperfect files:
  /// - `[ti:...]`, `[ar:...]` and other metadata tags are dropped
  /// - `[offset:-500]` shifts every timestamp (clamped at zero)
  /// - multiple timestamps on one line duplicate the line
  /// - `[mm:ss]`, `[mm:ss.x]`, `[mm:ss.xx]`, `[mm:ss.xxx]` (and `:` fractions)
  /// - unsorted lines are sorted by time; invalid tags are skipped and a
  ///   line with no valid timestamp becomes a plain-text line
  ///
  /// If any synced lines are found only those are returned (untimed lines
  /// in a synced file are dropped); otherwise the text is unsynced.
  static LyricsData parseLyrics(String raw) {
    final text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    var offset = Duration.zero;
    final offsetMatch = _offsetTag.firstMatch(text);
    if (offsetMatch != null) {
      final ms = int.tryParse(offsetMatch.group(1) ?? '');
      if (ms != null) offset = Duration(milliseconds: ms);
    }

    final synced = <LyricLine>[];
    final plain = <LyricLine>[];

    for (final rawLine in text.split('\n')) {
      var rest = rawLine.trim();
      if (rest.isEmpty) continue;

      final times = <Duration>[];
      while (rest.startsWith('[')) {
        final close = rest.indexOf(']');
        if (close < 0) break;
        final tag = rest.substring(1, close).trim();
        final match = _timestamp.firstMatch(tag);
        if (match != null) {
          final minutes = int.parse(match.group(1)!);
          final seconds = int.parse(match.group(2)!);
          final fraction = match.group(3);
          final millis = fraction == null
              ? 0
              : int.parse(fraction.padRight(3, '0'));
          var time =
              Duration(
                minutes: minutes,
                seconds: seconds,
                milliseconds: millis,
              ) +
              offset;
          if (time.isNegative) time = Duration.zero;
          times.add(time);
        } else if (_metadata.hasMatch(tag)) {
          // [ti:...], [ar:...], [offset:...], ... — not lyric text.
        }
        // Unknown/invalid bracket tags are stripped, not shown as lyrics.
        rest = rest.substring(close + 1).trim();
      }

      if (times.isEmpty) {
        if (rest.isNotEmpty) plain.add(LyricLine(Duration.zero, rest));
        continue;
      }
      for (final time in times) {
        synced.add(LyricLine(time, rest));
      }
    }

    if (synced.isEmpty) {
      return LyricsData(lines: plain, synced: false, rawText: text);
    }

    // Stable sort by time (Dart's List.sort is not guaranteed stable).
    final indexed = [for (var i = 0; i < synced.length; i++) (i, synced[i])];
    indexed.sort((a, b) {
      final byTime = a.$2.time.compareTo(b.$2.time);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
    return LyricsData(
      lines: [for (final e in indexed) e.$2],
      synced: true,
      rawText: text,
    );
  }
}
