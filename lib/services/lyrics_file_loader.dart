// Conditional loader for sidecar lyric files (see lib/platform/).
// ignore: avoid_relative_lib_imports
export 'lyrics_file_loader_stub.dart'
    if (dart.library.io) 'lyrics_file_loader_io.dart';
