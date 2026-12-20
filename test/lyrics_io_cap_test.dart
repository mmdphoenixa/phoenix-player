import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/lyrics_file_loader.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('phoenix_lyrics_cap_');
  });

  tearDown(() {
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {
      // Best-effort cleanup of the scratch directory.
    }
  });

  test('readTextFileImpl reads a normal sidecar', () async {
    final file = File('${tempDir.path}/song.lrc')
      ..writeAsStringSync('[00:01.00]hello\n');
    expect(await readTextFileImpl(file.path), contains('hello'));
  });

  test('readTextFileImpl rejects files over the size cap', () async {
    final file = File('${tempDir.path}/huge.lrc')
      ..writeAsStringSync('x' * (maxLyricsFileBytes + 1));
    expect(await readTextFileImpl(file.path), isNull);
  });

  test('readTextFileImpl returns null for missing files', () async {
    expect(await readTextFileImpl('${tempDir.path}/nope.lrc'), isNull);
  });
}
