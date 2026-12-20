/// Web stub: there is no local filesystem to read sidecar files from, and
/// nowhere to write a `.lrc` next to the audio file.
const bool supportsLyricsFileWriting = false;

/// Mirrors the IO implementation's cap (see lyrics_file_loader_io.dart).
const int maxLyricsFileBytes = 2 * 1024 * 1024;

Future<String?> readTextFileImpl(String path) async => null;

/// Saving lyrics is impossible without a local filesystem. Throws a
/// controlled [UnsupportedError] so the UI can show a message instead of
/// crashing or pretending the save succeeded.
Future<void> writeLyricsForSong(String audioPath, String contents) async {
  throw UnsupportedError(
    'Saving lyrics next to the audio file is not supported on this platform.',
  );
}

/// Deleting lyrics is impossible without a local filesystem.
Future<void> deleteLyricsSidecars(String audioPath) async {
  throw UnsupportedError(
    'Deleting lyrics next to the audio file is not supported on this platform.',
  );
}
