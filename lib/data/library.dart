import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Abstract cover artwork description. Generated covers are used for
/// scanned tracks, which rarely carry embedded artwork here.
enum ArtMotif {
  sun,
  wave,
  bloom,
  orbit,
  prism,
  grid,
  horizon,
  rain,
  haze,
  rings,
  blobs,
  arch,
}

@immutable
class ArtSpec {
  const ArtSpec({
    required this.colors,
    required this.motif,
    this.seed = 1,
    this.imageBytes,
  });

  final List<Color> colors;
  final ArtMotif motif;
  final int seed;

  /// Embedded cover art extracted from the audio file, when present.
  /// When set, widgets render this image instead of the generated motif.
  final Uint8List? imageBytes;

  Color get dominant => colors.first;
}

@immutable
class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration time;
  final String text;
}

@immutable
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.art,
    required this.trackNo,
    this.plays = 0,
    this.filePath,
    this.addedAt,
    this.year,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final ArtSpec art;
  final int trackNo;
  final int plays;

  /// Local audio file path for scanned tracks.
  /// Used to locate sidecar lyrics (`<name>.lrc` next to the audio file).
  final String? filePath;

  /// When a scanned track's file was last modified (its "date added" proxy
  /// for sorting).
  final DateTime? addedAt;

  /// Release year from the file's embedded tags, when present.
  final int? year;

  // NOTE: embedded cover bytes live only on [ArtSpec.imageBytes] (shared
  // per album by the scanner/controller). A second copy here was never
  // read anywhere and only risked retaining duplicate bytes per track.

  String get formattedDuration => formatDuration(duration);
}

@immutable
class Album {
  const Album({
    required this.title,
    required this.artist,
    required this.art,
    required this.songs,
    required this.year,
  });

  final String title;
  final String artist;
  final ArtSpec art;
  final List<Song> songs;
  final int year;
}

@immutable
class Artist {
  const Artist({required this.name, required this.art, required this.songs});

  final String name;
  final ArtSpec art;
  final List<Song> songs;
}

@immutable
class Playlist {
  Playlist({
    required this.id,
    required this.title,
    required this.description,
    required this.songs,
    this.isSmart = false,
  });

  final String id;
  final String title;
  final String description;
  final List<Song> songs;
  final bool isSmart;

  /// Returns a copy with the given fields replaced. A new instance is
  /// required for song-list changes because [totalDuration] is computed
  /// once per instance.
  Playlist copyWith({
    String? id,
    String? title,
    String? description,
    List<Song>? songs,
    bool? isSmart,
  }) {
    return Playlist(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      songs: songs ?? this.songs,
      isSmart: isSmart ?? this.isSmart,
    );
  }

  /// Computed once per instance (was a fold over every song on each access).
  late final Duration totalDuration = songs.fold(
    Duration.zero,
    (sum, song) => sum + song.duration,
  );

  String get meta =>
      '${songs.length} songs · ${formatLongDuration(totalDuration)}';
}

String formatDuration(Duration d) {
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

String formatLongDuration(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  if (hours > 0) return '$hours hr $minutes min';
  return '$minutes min';
}

// -----------------------------------------------------------------------------
// Artwork palettes
// -----------------------------------------------------------------------------

const ArtSpec artNightBloom = ArtSpec(
  motif: ArtMotif.bloom,
  seed: 3,
  colors: [
    Color(0xFF232946),
    Color(0xFF6D597A),
    Color(0xFFF28482),
    Color(0xFFFFE8D6),
  ],
);
const ArtSpec artGoldenHour = ArtSpec(
  motif: ArtMotif.sun,
  seed: 7,
  colors: [
    Color(0xFF7F4F24),
    Color(0xFFF6BD60),
    Color(0xFFF7EDE2),
    Color(0xFF84A59D),
  ],
);
const ArtSpec artSlowMotion = ArtSpec(
  motif: ArtMotif.wave,
  seed: 11,
  colors: [
    Color(0xFF22223B),
    Color(0xFF4A4E69),
    Color(0xFF9A8C98),
    Color(0xFFC9ADA7),
  ],
);
const ArtSpec artNeonGarden = ArtSpec(
  motif: ArtMotif.orbit,
  seed: 5,
  colors: [
    Color(0xFF0B132B),
    Color(0xFF1C2541),
    Color(0xFF3A506B),
    Color(0xFF5BC0BE),
  ],
);
const ArtSpec artPaperPlanes = ArtSpec(
  motif: ArtMotif.grid,
  seed: 9,
  colors: [
    Color(0xFFE8E8E4),
    Color(0xFFD8E2DC),
    Color(0xFFECE4DB),
    Color(0xFFF6BD60),
  ],
);
const ArtSpec artAfterHours = ArtSpec(
  motif: ArtMotif.prism,
  seed: 13,
  colors: [
    Color(0xFF10002B),
    Color(0xFF240046),
    Color(0xFF7B2CBF),
    Color(0xFFE0AAFF),
  ],
);
const ArtSpec artTidal = ArtSpec(
  motif: ArtMotif.horizon,
  seed: 4,
  colors: [
    Color(0xFF012A4A),
    Color(0xFF01497C),
    Color(0xFF2A6F97),
    Color(0xFFA9D6E5),
  ],
);
const ArtSpec artEchoChamber = ArtSpec(
  motif: ArtMotif.rings,
  seed: 8,
  colors: [
    Color(0xFF22223B),
    Color(0xFF4A4E69),
    Color(0xFF9A8C98),
    Color(0xFFF2E9E4),
  ],
);

/// Built-in catalogue is intentionally empty: the library is populated
/// only from the user's own music folders (see LibraryScanner).
const List<Album> kAlbums = [];

final List<Song> kSongs = [];

List<Artist> buildArtists([List<Song>? songs]) {
  final map = <String, List<Song>>{};
  for (final song in songs ?? kSongs) {
    map.putIfAbsent(song.artist, () => []).add(song);
  }
  return [
    for (final entry in map.entries)
      Artist(name: entry.key, art: entry.value.first.art, songs: entry.value),
  ];
}

const ArtSpec artLateNight = ArtSpec(
  motif: ArtMotif.haze,
  seed: 21,
  colors: [
    Color(0xFF171738),
    Color(0xFF2E1760),
    Color(0xFF7C4DFF),
    Color(0xFFB9A7FF),
  ],
);
const ArtSpec artSunday = ArtSpec(
  motif: ArtMotif.arch,
  seed: 17,
  colors: [
    Color(0xFFFFF3E0),
    Color(0xFFFFD6A5),
    Color(0xFFF7A072),
    Color(0xFFA8DADC),
  ],
);
const ArtSpec artFocus = ArtSpec(
  motif: ArtMotif.rings,
  seed: 23,
  colors: [
    Color(0xFFDDE5B6),
    Color(0xFFA98467),
    Color(0xFF6C584C),
    Color(0xFFADC178),
  ],
);
const ArtSpec artRoadTrip = ArtSpec(
  motif: ArtMotif.horizon,
  seed: 29,
  colors: [
    Color(0xFF3D405B),
    Color(0xFF81B29A),
    Color(0xFFF2CC8F),
    Color(0xFFE07A5F),
  ],
);

/// User playlists are created on-device (see PlaylistsScreen); there are
/// no pre-seeded demo playlists.
List<Playlist> buildUserPlaylists() => <Playlist>[];

const ArtSpec artDailyMix = ArtSpec(
  motif: ArtMotif.blobs,
  seed: 31,
  colors: [
    Color(0xFF0F2E22),
    Color(0xFF1D5B3F),
    Color(0xFF15E082),
    Color(0xFFF0FBF6),
  ],
);

// -----------------------------------------------------------------------------
// Lyrics
// -----------------------------------------------------------------------------

// Synced demo lyrics were removed together with the demo catalogue.
// Real lyrics are loaded from sidecar .lrc/.txt files by LyricsService.

/// Index of the last lyric line at or before [position], or -1 when the
/// position is before the first line. [lines] must be sorted by time
/// ascending (synced lyrics are sorted by LyricsService.parseLyrics);
/// this runs on every position tick while the lyrics panel is open, so
/// it binary-searches instead of scanning from the top each time.
int lyricIndexFor(List<LyricLine> lines, Duration position) {
  var lo = 0;
  var hi = lines.length - 1;
  var current = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (lines[mid].time <= position) {
      current = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return current;
}
