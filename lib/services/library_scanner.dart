import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:developer' as dev;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart' as amr;
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/library.dart';
import 'audio_metadata_parser.dart';

/// Scans music folders and builds a library from actual files.
class LibraryScanner {
  static const _supportedExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.ogg',
    '.m4a',
    '.aac',
    '.opus',
    '.wma',
    '.alac',
    '.aiff',
    '.aif',
    '.oga',
  };

  static bool isSupportedAudioPath(String path) =>
      _supportedExtensions.contains(p.extension(path).toLowerCase());

  /// In-memory metadata reuse keyed by path, validated by size+mtime —
  /// the in-session equivalent of Dopamine's TrackVerifier: a rescan
  /// (startup, manual refresh, folder-watcher event) re-parses only
  /// new/changed files instead of every file in the library. Entries for
  /// files that disappear are pruned on the next scan of their folder.
  static final _metadataCache =
      <String, ({int size, DateTime modified, ScannedSong song})>{};

  // --- Persistent metadata cache (folder structure/metadata only) ---
  // Survives restarts in %APPDATA%\PhoenixPlayer\library_cache.json.
  // Entries store path+size+mtime-validated tag fields but never audio
  // or picture bytes. Files WITH embedded pictures are deliberately not
  // served from disk (their covers would be lost), so they re-parse on
  // restart exactly as before; picture-free files skip parsing entirely.
  static bool get _diskCacheDisabled =>
      Platform.environment.containsKey('FLUTTER_TEST');

  static String? get _diskCachePath {
    if (_diskCacheDisabled) return null;
    try {
      final appData = Platform.environment['APPDATA'];
      if (appData == null || appData.isEmpty) return null;
      return '$appData${Platform.pathSeparator}PhoenixPlayer'
          '${Platform.pathSeparator}library_cache.json';
    } catch (_) {
      return null;
    }
  }

  static Map<String, Map<String, dynamic>>? _diskCache;
  static Timer? _diskCacheSaveTimer;

  /// Loads the disk cache without blocking the UI isolate: the file
  /// read is async and the JSON decode (potentially megabytes for large
  /// libraries) runs in a worker isolate via compute(), falling back to
  /// synchronous decoding if isolates are unavailable.
  static Future<Map<String, Map<String, dynamic>>> _loadDiskCache() async {
    final loaded = _diskCache;
    if (loaded != null) return loaded;
    final cache = <String, Map<String, dynamic>>{};
    try {
      final path = _diskCachePath;
      if (path != null) {
        final file = File(path);
        if (await file.exists()) {
          final content = await file.readAsString();
          Map<String, Map<String, dynamic>> decoded;
          try {
            decoded = await compute(_decodeDiskCacheJson, content);
          } catch (_) {
            decoded = _decodeDiskCacheJson(content);
          }
          cache.addAll(decoded);
        }
      }
    } catch (_) {
      // Corrupt/unreadable cache: start empty, it rewrites itself.
    }
    return _diskCache = cache;
  }

  static void _scheduleDiskCacheSave() {
    if (_diskCacheDisabled) return;
    _diskCacheSaveTimer?.cancel();
    _diskCacheSaveTimer = Timer(const Duration(seconds: 1), () {
      unawaited(_saveDiskCache());
    });
  }

  static String? _lastWrittenDiskCacheJson;

  static Future<void> _saveDiskCache() async {
    final path = _diskCachePath;
    final cache = _diskCache;
    if (path == null || cache == null) return;
    try {
      // Encode off the UI isolate: a large library's JSON can take
      // tens of ms, and this runs right after scans.
      String encoded;
      try {
        encoded = await compute(_encodeDiskCacheJson, cache);
      } catch (_) {
        encoded = jsonEncode(cache);
      }
      // Skip the write entirely when nothing changed (rescans of an
      // untouched library re-encode to the identical payload).
      if (encoded == _lastWrittenDiskCacheJson) return;
      _lastWrittenDiskCacheJson = encoded;
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsString(encoded, flush: true);
    } catch (_) {
      // Cache persistence is best-effort only.
    }
  }

  /// Drops cached metadata (memory + disk) for tracks under [folder].
  /// Called when a folder is removed so stale entries for deleted
  /// files don't linger until the next full scan prunes them.
  static void pruneFolderCache(String folder) {
    final prefix = folder.toLowerCase().replaceAll('/', r'\');
    final scoped = prefix.endsWith(r'\') ? prefix : '$prefix\\';
    bool under(String p) =>
        p.toLowerCase().replaceAll('/', r'\').startsWith(scoped);
    _metadataCache.removeWhere((path, _) => under(path));
    final disk = _diskCache;
    if (disk == null) return;
    final before = disk.length;
    disk.removeWhere((path, _) => under(path));
    if (disk.length != before) _scheduleDiskCacheSave();
  }

  static ScannedSong? _songFromDiskEntry(String path, Map<String, dynamic> e) {
    try {
      return ScannedSong(
        id: path,
        title: e['title'] as String? ?? '',
        artist: e['artist'] as String? ?? '',
        album: e['album'] as String? ?? '',
        duration: Duration(
          milliseconds: (e['durationMs'] as num?)?.toInt() ?? 0,
        ),
        filePath: path,
        fileSize: (e['size'] as num).toInt(),
        modifiedTime: DateTime.fromMillisecondsSinceEpoch(
          (e['modifiedMs'] as num).toInt(),
        ),
        trackNo: (e['trackNo'] as num?)?.toInt() ?? 0,
        year: (e['year'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Scan a directory recursively for audio files.
  static Future<List<ScannedSong>> scanDirectory(String directoryPath) async {
    final directory = Directory(directoryPath);
    if (!await directory.exists()) return [];

    final files = <File>[];
    await _collectAudioFiles(directory, files);

    // Stat everything first (cheap async IO): unchanged files are served
    // from _metadataCache without touching their tags or artwork.
    final diskCache = await _loadDiskCache();
    final stats = await Future.wait(files.map((file) => file.stat()));
    final byPath = <String, ScannedSong>{};
    final toParse = <String>[];
    final seenPaths = <String>{};
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final stat = stats[i];
      if (stat.type != FileSystemEntityType.file) continue;
      seenPaths.add(file.path);
      final cached = _metadataCache[file.path];
      if (cached != null &&
          cached.size == stat.size &&
          cached.modified == stat.modified) {
        byPath[file.path] = cached.song;
        continue;
      }
      // Persistent cache: only picture-free entries are served (see the
      // _diskCache docs); anything else falls through to a real parse.
      final disk = diskCache[file.path];
      if (disk != null &&
          disk['size'] == stat.size &&
          disk['modifiedMs'] == stat.modified.millisecondsSinceEpoch &&
          disk['hasPicture'] != true) {
        final song = _songFromDiskEntry(file.path, disk);
        if (song != null) {
          byPath[file.path] = song;
          _metadataCache[file.path] = (
            size: song.fileSize,
            modified: song.modifiedTime,
            song: song,
          );
          continue;
        }
      }
      toParse.add(file.path);
    }
    _metadataCache.removeWhere((path, _) => !seenPaths.contains(path));
    // Prune disk entries under this directory that no longer exist.
    final dirPrefix = directoryPath.toLowerCase().replaceAll('/', r'\');
    final scopedPrefix = dirPrefix.endsWith(r'\') ? dirPrefix : '$dirPrefix\\';
    final beforeDiskCount = diskCache.length;
    diskCache.removeWhere(
      (path, _) =>
          path.toLowerCase().replaceAll('/', r'\').startsWith(scopedPrefix) &&
          !seenPaths.contains(path),
    );
    if (diskCache.length != beforeDiskCount) _scheduleDiskCacheSave();

    // Parse only new/changed files, in batches on a worker isolate
    // (Dopamine runs indexing in a Node worker thread for the same
    // reason: tag parsing must not block the UI isolate). Falls back to
    // synchronous parsing if the isolate cannot run (e.g. some test
    // environments).
    const batchSize = 32;
    for (var i = 0; i < toParse.length; i += batchSize) {
      final batch = toParse.sublist(i, math.min(i + batchSize, toParse.length));
      List<ScannedSong> results;
      try {
        results = await compute(_extractMetadataBatch, batch);
      } catch (_) {
        results = _extractMetadataBatch(batch);
      }
      for (final song in results) {
        byPath[song.filePath] = song;
        _metadataCache[song.filePath] = (
          size: song.fileSize,
          modified: song.modifiedTime,
          song: song,
        );
        diskCache[song.filePath] = {
          'size': song.fileSize,
          'modifiedMs': song.modifiedTime.millisecondsSinceEpoch,
          'title': song.title,
          'artist': song.artist,
          'album': song.album,
          'durationMs': song.duration.inMilliseconds,
          'trackNo': song.trackNo,
          'year': song.year,
          'hasPicture':
              song.pictureBytes != null && song.pictureBytes!.isNotEmpty,
        };
      }
      if (results.isNotEmpty) _scheduleDiskCacheSave();
    }

    // Preserve discovery order.
    final ordered = [
      for (final file in files)
        if (byPath[file.path] != null) byPath[file.path]!,
    ];

    // Memory: embedded pictures are the largest objects the scan
    // retains (up to 512KB each). Every track of an album usually
    // embeds the same cover, but each file parses into its own byte
    // list, and _metadataCache pins one ScannedSong per file for the
    // whole session — a 4,000-track library could pin thousands of
    // duplicate copies of a few hundred covers. Share the first
    // track's byte list across its album (identical() references, no
    // copying) and point the in-memory cache at the deduped copies so
    // the duplicates become unreachable.
    final deduped = dedupeAlbumPictures(ordered);
    for (final song in deduped) {
      final cached = _metadataCache[song.filePath];
      if (cached != null && !identical(cached.song, song)) {
        _metadataCache[song.filePath] = (
          size: cached.size,
          modified: cached.modified,
          song: song,
        );
      }
    }
    return deduped;
  }

  /// Returns [songs] with per-album embedded pictures shared by
  /// reference: tracks of the same artist+album whose picture bytes
  /// differ (distinct lists parsed from each file) are replaced by
  /// copies pointing at the first track's list for that album. Tracks
  /// without pictures, and first occurrences, pass through unchanged
  /// (identical instances), so callers can cheaply detect the no-op.
  @visibleForTesting
  static List<ScannedSong> dedupeAlbumPictures(List<ScannedSong> songs) {
    final sharedByAlbum = <String, Uint8List>{};
    var changed = false;
    final result = <ScannedSong>[];
    for (final song in songs) {
      final picture = song.pictureBytes;
      if (picture == null || picture.isEmpty) {
        result.add(song);
        continue;
      }
      final key = '${song.artist}\t${song.album}';
      final shared = sharedByAlbum.putIfAbsent(key, () => picture);
      if (identical(shared, picture)) {
        result.add(song);
      } else {
        changed = true;
        result.add(song.copyWith(pictureBytes: shared));
      }
    }
    return changed ? result : songs;
  }

  static Future<void> _collectAudioFiles(
    Directory dir,
    List<File> files,
  ) async {
    try {
      await for (final entity in dir.list(recursive: false)) {
        if (entity is File) {
          if (isSupportedAudioPath(entity.path)) files.add(entity);
        } else if (entity is Directory) {
          await _collectAudioFiles(entity, files);
        }
      }
    } catch (e) {
      // Ignore permission errors for individual directories
      dev.log('Error scanning ${dir.path}: $e');
    }
  }

  /// Extract metadata from an audio file: embedded tags first
  /// ([AudioMetadataParser]), filename/folder heuristics as fallback.
  /// Synchronous on purpose: this runs inside worker-isolate batches
  /// (see [_extractMetadataBatch]); the first scan must not block the UI.
  static ScannedSong? _extractMetadataSync(File file) {
    try {
      final stat = file.statSync();
      final fileName = p.basenameWithoutExtension(file.path);
      final parentDir = p.basename(p.dirname(file.path));

      // Filename fallback: "Artist - Title" (with an optional leading
      // track number like "03 - Artist - Title" / "03. Title").
      String title = fileName;
      String artist = parentDir;
      String album = parentDir;
      int? filenameTrack;
      var remainder = fileName;
      final trackPrefix = RegExp(r'^\s*(\d{1,3})\s*[-._]\s+(.*)$')
          .firstMatch(remainder);
      if (trackPrefix != null) {
        filenameTrack = int.tryParse(trackPrefix.group(1)!);
        remainder = trackPrefix.group(2)!;
        title = remainder;
      }
      if (remainder.contains(' - ')) {
        final parts = remainder.split(' - ');
        if (parts.length >= 2) {
          artist = parts[0].trim();
          title = parts.sublist(1).join(' - ').trim();
        }
      }

      final info = _readEmbeddedMetadataSync(file, stat.size);
      final duration = (info.duration != null && info.duration! > Duration.zero)
          ? info.duration!
          : _estimateDurationFromSize(file.path, stat.size);

      return ScannedSong(
        id: file.path, // Use path as unique ID
        title: _nonEmpty(info.title) ?? title,
        artist: _nonEmpty(info.artist) ?? artist,
        album: _nonEmpty(info.album) ?? album,
        duration: duration,
        filePath: file.path,
        fileSize: stat.size,
        modifiedTime: stat.modified,
        trackNo: info.trackNo ?? filenameTrack ?? 0,
        year: info.year,
        pictureBytes: info.pictureBytes,
      );
    } catch (e) {
      dev.log('Error extracting metadata from ${file.path}: $e');
      return null;
    }
  }

  static String? _nonEmpty(String? value) {
    final cleaned = value?.trim();
    return (cleaned == null || cleaned.isEmpty) ? null : cleaned;
  }

  /// Reads embedded tags: the `audio_metadata_reader` package first
  /// (battle-tested container parsers), then the built-in
  /// [AudioMetadataParser] for anything it misses (raw AAC, Opus, …).
  static AudioMetadataInfo? _readWithPackage(File file) {
    try {
      final m = amr.readMetadata(file, getImage: true);
      // Keep the smallest suitable picture instead of the first one: files
      // often embed several sizes, and retained/decoded bytes dominate
      // list-scroll memory.
      Uint8List? picture;
      for (final candidate in m.pictures) {
        final bytes = candidate.bytes;
        if (bytes.isEmpty ||
            bytes.length > AudioMetadataParser.maxPictureBytes) {
          continue;
        }
        if (picture == null || bytes.length < picture.length) {
          picture = bytes;
        }
      }
      final year = m.year;
      return AudioMetadataInfo(
        title: m.title,
        artist: m.artist ?? m.albumArtist,
        album: m.album,
        trackNo: m.trackNumber,
        year: (year != null && year.year > 0) ? year.year : null,
        duration: m.duration,
        pictureBytes: picture,
      );
    } catch (_) {
      return null;
    }
  }

  static AudioMetadataInfo _mergeInfo(
    AudioMetadataInfo primary,
    AudioMetadataInfo fallback,
  ) => AudioMetadataInfo(
    title: primary.title ?? fallback.title,
    artist: primary.artist ?? fallback.artist,
    album: primary.album ?? fallback.album,
    trackNo: primary.trackNo ?? fallback.trackNo,
    year: primary.year ?? fallback.year,
    duration: primary.duration ?? fallback.duration,
    pictureBytes: primary.pictureBytes ?? fallback.pictureBytes,
  );

  static AudioMetadataInfo _readEmbeddedMetadataSync(File file, int fileSize) {
    if (fileSize <= 0) return const AudioMetadataInfo();

    final fromPackage = _readWithPackage(file);
    // Only skip the built-in parser when the package produced a complete
    // record; partial results (e.g. a WAV parser that misses the album
    // tag) are merged with the fallback below.
    final packageComplete =
        fromPackage != null &&
        fromPackage.title != null &&
        fromPackage.artist != null &&
        fromPackage.album != null &&
        fromPackage.duration != null;
    if (packageComplete) return fromPackage;

    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      final ext = p.extension(file.path).toLowerCase();

      final headLen = math.min(fileSize, 128 * 1024);
      final head = raf.readSync(headLen);

      final tailLen = math.min(fileSize, 128 * 1024);
      raf.setPositionSync(fileSize - tailLen);
      final tail = raf.readSync(tailLen);

      Uint8List? id3Tag;
      if (head.length >= 10 &&
          head[0] == 0x49 &&
          head[1] == 0x44 &&
          head[2] == 0x33) {
        final tagSize =
            10 +
            (((head[6] & 0x7f) << 21) |
                ((head[7] & 0x7f) << 14) |
                ((head[8] & 0x7f) << 7) |
                (head[9] & 0x7f));
        final readLen = math.min(fileSize, math.min(tagSize, 1024 * 1024));
        raf.setPositionSync(0);
        id3Tag = raf.readSync(readLen);
      }

      Uint8List? moov;
      if (ext == '.m4a' || ext == '.mp4' || ext == '.alac') {
        moov = _readMp4MoovSync(raf, fileSize);
      }

      final fallback = AudioMetadataParser.parse(
        head: head,
        tail: tail,
        fileSize: fileSize,
        extension: ext,
        id3Tag: id3Tag,
        mp4Moov: moov,
      );
      return fromPackage == null ? fallback : _mergeInfo(fromPackage, fallback);
    } catch (e) {
      dev.log('Error reading tags from ${file.path}: $e');
      return fromPackage ?? const AudioMetadataInfo();
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {
        // Already closed by a failed read above; nothing to release.
      }
    }
  }

  /// Locates the top-level `moov` box by walking box headers (seeking past
  /// media data), then reads it (capped) for tag/duration parsing.
  static Uint8List? _readMp4MoovSync(RandomAccessFile raf, int fileSize) {
    var offset = 0;
    while (offset + 8 <= fileSize) {
      raf.setPositionSync(offset);
      final header = raf.readSync(16);
      if (header.length < 8) return null;
      var boxSize =
          (header[0] << 24) | (header[1] << 16) | (header[2] << 8) | header[3];
      final type = String.fromCharCodes(header.sublist(4, 8));
      var headerLen = 8;
      if (boxSize == 1) {
        if (header.length < 16) return null;
        var v = 0;
        for (var i = 8; i < 16; i++) {
          v = (v << 8) | header[i];
        }
        boxSize = v;
        headerLen = 16;
      } else if (boxSize == 0) {
        boxSize = fileSize - offset;
      }
      if (boxSize < headerLen) return null;
      if (type == 'moov') {
        raf.setPositionSync(offset);
        return raf.readSync(math.min(boxSize, 2 * 1024 * 1024));
      }
      offset += boxSize;
    }
    return null;
  }

  static Duration _estimateDurationFromSize(String path, int size) {
    // Very rough estimation based on bitrate assumptions (fallback only,
    // used when a file carries no usable duration header).
    final ext = p.extension(path).toLowerCase();
    int estimatedBitrate; // kbps
    switch (ext) {
      case '.mp3':
        estimatedBitrate = 256;
        break;
      case '.flac':
        estimatedBitrate = 800;
        break;
      case '.wav':
      case '.aiff':
      case '.aif':
        estimatedBitrate = 1411;
        break;
      case '.ogg':
        estimatedBitrate = 192;
        break;
      case '.m4a':
      case '.aac':
        estimatedBitrate = 256;
        break;
      case '.opus':
        estimatedBitrate = 128;
        break;
      default:
        estimatedBitrate = 256;
    }
    // duration (seconds) = size (bytes) * 8 / bitrate (bps)
    final seconds = (size * 8 / (estimatedBitrate * 1000)).round();
    return Duration(seconds: seconds.clamp(1, 7200)); // clamp between 1s and 2h
  }

  /// Pick a folder using the system file picker.
  static Future<String?> pickMusicFolder() async {
    try {
      final result = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Select Music Folder',
      );
      return result;
    } catch (e) {
      dev.log('Error picking folder: $e');
      return null;
    }
  }

  /// Pick a single image file for the player background corner
  /// (spotlight). Returns null when cancelled or unavailable.
  static Future<String?> pickBackgroundImage() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        dialogTitle: 'Choose background image',
      );
      return result?.files.single.path;
    } catch (e) {
      dev.log('Error picking background image: $e');
      return null;
    }
  }

  /// Whether [directoryPath] exists and is a readable directory.
  /// Returns false on web and on any filesystem error.
  static Future<bool> directoryExists(String directoryPath) async {
    try {
      return await Directory(directoryPath).exists();
    } catch (_) {
      return false;
    }
  }

  /// Watches [folder] (recursively) for audio-file changes and emits the
  /// changed paths. Errors are swallowed (a missing folder simply yields
  /// no events) so callers can subscribe unconditionally.
  static Stream<String> watchFolder(String folder) {
    late StreamController<String> controller;
    final subscriptions = <StreamSubscription<FileSystemEvent>>[];
    controller = StreamController<String>(
      onListen: () {
        try {
          final sub = Directory(folder)
              .watch(recursive: true)
              .listen(
                (event) {
                  if (isSupportedAudioPath(event.path) &&
                      !controller.isClosed) {
                    controller.add(event.path);
                  }
                },
                onError: (_) {},
                cancelOnError: false,
              );
          subscriptions.add(sub);
        } catch (_) {
          controller.close();
        }
      },
      onCancel: () async {
        for (final sub in subscriptions) {
          await sub.cancel();
        }
        subscriptions.clear();
      },
    );
    return controller.stream;
  }

  /// Request storage permission on Windows (not strictly needed but good practice).
  static Future<bool> requestStoragePermission() async {
    if (Platform.isWindows) return true;
    final status = await Permission.storage.request();
    return status.isGranted;
  }

  /// Scan multiple folders and merge results.
  static Future<List<ScannedSong>> scanFolders(List<String> folders) async {
    final allSongs = <ScannedSong>[];
    for (final folder in folders) {
      final songs = await scanDirectory(folder);
      allSongs.addAll(songs);
    }
    // Deduplicate by file path
    final seen = <String>{};
    return allSongs.where((song) => seen.add(song.filePath)).toList();
  }
}

/// Top-level JSON encode for the disk metadata cache, run via compute()
/// so encoding a large library never hitches the UI isolate.
String _encodeDiskCacheJson(Map<String, Map<String, dynamic>> cache) =>
    jsonEncode(cache);

/// Top-level JSON decode for the disk metadata cache, run via compute()
/// so a multi-megabyte cache file cannot hitch the UI thread on startup.
Map<String, Map<String, dynamic>> _decodeDiskCacheJson(String content) {
  final cache = <String, Map<String, dynamic>>{};
  final decoded = jsonDecode(content);
  if (decoded is Map<String, dynamic>) {
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (value is Map) {
        cache[entry.key] = value.cast<String, dynamic>();
      }
    }
  }
  return cache;
}

/// Worker-isolate entry point for [LibraryScanner.scanDirectory]:
/// extracts metadata for a batch of paths off the UI isolate (mirrors
/// Dopamine's indexing worker thread). Top-level so `compute` can run it.
List<ScannedSong> _extractMetadataBatch(List<String> paths) {
  final songs = <ScannedSong>[];
  for (final path in paths) {
    final song = LibraryScanner._extractMetadataSync(File(path));
    if (song != null) songs.add(song);
  }
  return songs;
}

/// Represents a song scanned from the file system.
class ScannedSong {
  const ScannedSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.filePath,
    required this.fileSize,
    required this.modifiedTime,
    this.trackNo = 0,
    this.year,
    this.pictureBytes,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final String filePath;
  final int fileSize;
  final DateTime modifiedTime;

  /// Track number from embedded tags (or filename), 0 when unknown.
  final int trackNo;

  /// Release year from embedded tags, when present.
  final int? year;

  /// Embedded cover art bytes, when present.
  final Uint8List? pictureBytes;

  /// Copy with [pictureBytes] replaced (used to share one album cover's
  /// bytes across tracks instead of retaining per-file duplicates).
  ScannedSong copyWith({Uint8List? pictureBytes}) => ScannedSong(
    id: id,
    title: title,
    artist: artist,
    album: album,
    duration: duration,
    filePath: filePath,
    fileSize: fileSize,
    modifiedTime: modifiedTime,
    trackNo: trackNo,
    year: year,
    pictureBytes: pictureBytes ?? this.pictureBytes,
  );

  Song toSong(ArtSpec art) => Song(
    id: id,
    title: title,
    artist: artist,
    album: album,
    duration: duration,
    art: art,
    trackNo: trackNo,
    filePath: filePath,
    addedAt: modifiedTime,
    year: year,
  );
}
