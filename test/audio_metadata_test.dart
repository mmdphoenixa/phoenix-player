import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/audio_metadata_parser.dart';
import 'package:phoenix_player/services/library_scanner.dart';

Uint8List _u32beBytes(int v) => Uint8List.fromList([
  (v >> 24) & 0xff,
  (v >> 16) & 0xff,
  (v >> 8) & 0xff,
  v & 0xff,
]);

Uint8List _u32leBytes(int v) => Uint8List.fromList([
  v & 0xff,
  (v >> 8) & 0xff,
  (v >> 16) & 0xff,
  (v >> 24) & 0xff,
]);

Uint8List _box(String type, List<int> payload) {
  final out = BytesBuilder();
  out.add(_u32beBytes(8 + payload.length));
  out.add(type.codeUnits);
  out.add(payload);
  return out.takeBytes();
}

/// Minimal FLAC: STREAMINFO (44100 Hz, 441000 samples = 10 s) + a Vorbis
/// comment block with title/artist/track/date.
Uint8List _flacFile() {
  final streamInfo = Uint8List(34);
  streamInfo[10] = (44100 >> 12) & 0xff;
  streamInfo[11] = (44100 >> 4) & 0xff;
  streamInfo[12] = ((44100 & 0xf) << 4) | 0x00; // channels/bps ignored here
  streamInfo[13] = (441000 >> 24) & 0xff;
  streamInfo[14] = (441000 >> 16) & 0xff;
  streamInfo[15] = (441000 >> 8) & 0xff;
  streamInfo[16] = 441000 & 0xff;

  final comment = BytesBuilder();
  comment.add(_u32leBytes(0)); // vendor length
  comment.add(_u32leBytes(4)); // entry count
  for (final entry in [
    'TITLE=Flac Title',
    'ARTIST=Flac Artist',
    'ALBUM=Flac Album',
    'TRACKNUMBER=3/10',
  ]) {
    final bytes = entry.codeUnits;
    comment.add(_u32leBytes(bytes.length));
    comment.add(bytes);
  }
  final commentBytes = comment.takeBytes();

  Uint8List block(int type, bool last, Uint8List payload) {
    final out = BytesBuilder();
    out.add([(last ? 0x80 : 0x00) | type]);
    out.add([
      (payload.length >> 16) & 0xff,
      (payload.length >> 8) & 0xff,
      payload.length & 0xff,
    ]);
    out.add(payload);
    return out.takeBytes();
  }

  final out = BytesBuilder()
    ..add('fLaC'.codeUnits)
    ..add(block(0, false, streamInfo))
    ..add(block(4, true, commentBytes));
  return out.takeBytes();
}

/// Minimal WAV: fmt (8000 Hz, byteRate 16000), LIST/INFO tags, then 16000
/// data bytes == exactly 1 second.
Uint8List _wavFile() {
  final out = BytesBuilder();
  final chunks = BytesBuilder();

  void chunk(String id, List<int> payload) {
    chunks.add(id.codeUnits);
    chunks.add(_u32leBytes(payload.length));
    chunks.add(payload);
    if (payload.length.isOdd) chunks.add([0]);
  }

  final fmt = BytesBuilder()
    ..add(Uint8List.fromList([1, 0])) // PCM
    ..add(Uint8List.fromList([1, 0])) // channels
    ..add(_u32leBytes(8000))
    ..add(_u32leBytes(16000)) // byte rate
    ..add(Uint8List.fromList([2, 0])) // block align
    ..add(Uint8List.fromList([16, 0])); // bits
  chunk('fmt ', fmt.takeBytes().toList());

  final info = BytesBuilder()..add('INFO'.codeUnits);
  void tag(String id, String value) {
    final bytes = [...value.codeUnits, 0];
    info.add(id.codeUnits);
    info.add(_u32leBytes(bytes.length));
    info.add(bytes);
    if (bytes.length.isOdd) info.add([0]);
  }

  tag('INAM', 'Wav Title');
  tag('IART', 'Wav Artist');
  tag('IPRM', 'Wav Album');
  tag('ICRD', '2021-05-06');
  chunk('LIST', info.takeBytes().toList());

  chunk('data', List<int>.filled(16000, 0));

  final body = chunks.takeBytes();
  out
    ..add('RIFF'.codeUnits)
    ..add(_u32leBytes(4 + body.length))
    ..add('WAVE'.codeUnits)
    ..add(body);
  return out.takeBytes();
}

Uint8List _id3v2Tag() {
  final frames = BytesBuilder();
  void frame(String id, String value) {
    final body = [3, ...value.codeUnits]; // encoding: UTF-8
    frames
      ..add(id.codeUnits)
      ..add(_u32beBytes(body.length))
      ..add([0, 0])
      ..add(body);
  }

  frame('TIT2', 'Tag Title');
  frame('TPE1', 'Tag Artist');
  frame('TALB', 'Tag Album');
  frame('TRCK', '7/12');
  frame('TYER', '2019');

  final payload = frames.takeBytes();
  final size = payload.length;
  final header = [
    0x49, 0x44, 0x33, 3, 0, 0, // "ID3", v2.3, no flags
    (size >> 21) & 0x7f,
    (size >> 14) & 0x7f,
    (size >> 7) & 0x7f,
    size & 0x7f,
  ];
  return Uint8List.fromList([...header, ...payload]);
}

Uint8List _id3v1Tail({
  String title = 'Legacy Title',
  String artist = 'Legacy Artist',
  String album = 'Legacy Album',
  String year = '1998',
  int track = 5,
}) {
  final bytes = Uint8List(128);
  void put(int at, String value) {
    final codes = value.codeUnits;
    for (var i = 0; i < codes.length && i < 30; i++) {
      bytes[at + i] = codes[i];
    }
  }

  bytes.setAll(0, 'TAG'.codeUnits);
  put(3, title);
  put(33, artist);
  put(63, album);
  put(93, year);
  bytes[125] = 0;
  bytes[126] = track;
  return bytes;
}

Uint8List _mp4Moov() {
  // mvhd (version 0): timescale 1000, duration 30500 -> 30.5 s
  final mvhdPayload = BytesBuilder()
    ..add([0, 0, 0, 0]) // version/flags
    ..add(_u32beBytes(0)) // created
    ..add(_u32beBytes(0)) // modified
    ..add(_u32beBytes(1000)) // timescale
    ..add(_u32beBytes(30500)); // duration

  Uint8List dataBox(String value) {
    final payload = BytesBuilder()
      ..add([0, 0, 0, 1, 0, 0, 0, 0]) // type=UTF-8 + locale
      ..add(value.codeUnits);
    return _box('data', payload.takeBytes().toList());
  }

  Uint8List entry(String type, List<int> payload) => _box(type, payload);

  final ilst = _box('ilst', [
    ...entry('©nam', dataBox('Mp4 Title').toList()),
    ...entry('©ART', dataBox('Mp4 Artist').toList()),
    ...entry('©alb', dataBox('Mp4 Album').toList()),
    ...entry('©day', dataBox('2023-01-01').toList()),
    ...entry(
      'trkn',
      _box('data', [
        0, 0, 0, 0, 0, 0, 0, 0, // type/locale
        0, 0, 0, 4, 0, 9, // reserved/track/total
      ]).toList(),
    ),
  ]);
  final meta = _box('meta', [0, 0, 0, 0, ...ilst]);
  final udta = _box('udta', meta.toList());
  return _box('moov', [
    ..._box('mvhd', mvhdPayload.takeBytes().toList()),
    ...udta,
  ]);
}

void main() {
  group('FLAC', () {
    test('STREAMINFO duration and Vorbis comments', () {
      final bytes = _flacFile();
      final info = AudioMetadataParser.parse(
        head: bytes,
        tail: bytes,
        fileSize: bytes.length,
        extension: '.flac',
      );
      expect(info.duration, const Duration(seconds: 10));
      expect(info.title, 'Flac Title');
      expect(info.artist, 'Flac Artist');
      expect(info.album, 'Flac Album');
      expect(info.trackNo, 3);
    });
  });

  group('WAV', () {
    test('INFO tags and exact duration from byte rate', () {
      final bytes = _wavFile();
      final info = AudioMetadataParser.parse(
        head: bytes,
        tail: bytes,
        fileSize: bytes.length,
        extension: '.wav',
      );
      expect(info.title, 'Wav Title');
      expect(info.artist, 'Wav Artist');
      expect(info.album, 'Wav Album');
      expect(info.year, 2021);
      expect(info.duration, const Duration(seconds: 1));
    });
  });

  group('MP3 tags', () {
    test('ID3v2 text frames', () {
      final tag = _id3v2Tag();
      final info = AudioMetadataParser.parse(
        head: tag,
        tail: tag,
        fileSize: tag.length,
        extension: '.mp3',
        id3Tag: tag,
      );
      expect(info.title, 'Tag Title');
      expect(info.artist, 'Tag Artist');
      expect(info.album, 'Tag Album');
      expect(info.trackNo, 7);
      expect(info.year, 2019);
    });

    test('ID3v1 fallback', () {
      final tail = _id3v1Tail();
      final head = Uint8List.fromList([...tail, ...List<int>.filled(64, 0)]);
      final info = AudioMetadataParser.parse(
        head: head,
        tail: tail,
        fileSize: 128,
        extension: '.mp3',
      );
      expect(info.title, 'Legacy Title');
      expect(info.artist, 'Legacy Artist');
      expect(info.album, 'Legacy Album');
      expect(info.year, 1998);
      expect(info.trackNo, 5);
    });
  });

  group('MP4/M4A', () {
    test('mvhd duration and ilst tags', () {
      final moov = _mp4Moov();
      final info = AudioMetadataParser.parse(
        head: moov,
        tail: moov,
        fileSize: moov.length,
        extension: '.m4a',
        mp4Moov: moov,
      );
      expect(info.title, 'Mp4 Title');
      expect(info.artist, 'Mp4 Artist');
      expect(info.album, 'Mp4 Album');
      expect(info.year, 2023);
      expect(info.trackNo, 4);
      expect(info.duration, const Duration(milliseconds: 30500));
    });

    test('ftyp magic wins over a wrong .mp3 extension (misnamed M4A)', () {
      // Regression: MP4 payloads saved as .mp3 were parsed as MP3 —
      // frame-sync hunting inside MP4 data produced a bogus duration
      // (timeline showing ~half/double the real length). The parser
      // must dispatch on the container magic, not the extension.
      final moov = _mp4Moov();
      final head = BytesBuilder()
        ..add(_box('ftyp', [0, 0, 0, 0, ...'M4A isom'.codeUnits]).toList())
        ..add(moov.toList());
      final headBytes = head.takeBytes();
      final info = AudioMetadataParser.parse(
        head: headBytes,
        tail: headBytes,
        fileSize: headBytes.length,
        extension: '.mp3',
        mp4Moov: moov,
      );
      expect(info.title, 'Mp4 Title');
      expect(info.artist, 'Mp4 Artist');
      expect(info.duration, const Duration(milliseconds: 30500));
    });

    test(
      'leaf payloads are not walked as nested boxes (no stack overflow)',
      () {
        // Regression: _parseMp4 used to recurse into EVERY box's payload,
        // including sample-table/free-space leaves whose arbitrary bytes
        // look like deeply nested boxes — real M4A files overflowed the
        // stack (caught by the scanner as a failed parse → bitrate
        // estimate duration). A leaf full of fake nested box headers
        // must simply be skipped.
        final fakeNested = BytesBuilder();
        for (var i = 0; i < 2000; i++) {
          fakeNested.add([0, 0, 0, 16, ...'free'.codeUnits, 0, 0, 0, 0]);
        }
        final moov = _box('moov', [
          ..._mp4Moov().sublist(8), // mvhd + udta/meta/ilst contents
          ..._box('trak', [
            ..._box('mdia', [
              ..._box('minf', [
                ..._box('stbl', [
                  ..._box('stts', fakeNested.takeBytes().toList()),
                ]),
              ]),
            ]),
          ]),
        ]);
        final info = AudioMetadataParser.parse(
          head: moov,
          tail: moov,
          fileSize: moov.length,
          extension: '.m4a',
          mp4Moov: moov,
        );
        expect(info.title, 'Mp4 Title');
        expect(info.duration, const Duration(milliseconds: 30500));
      },
    );
  });

  group('LibraryScanner integration', () {
    test('scanDirectory surfaces embedded tags and exact duration', () async {
      final dir = await Directory.systemTemp.createTemp('phoenix_meta_test_');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {
          // Best-effort cleanup.
        }
      });

      final file = File('${dir.path}${Platform.pathSeparator}track.wav');
      await file.writeAsBytes(_wavFile());

      final songs = await LibraryScanner.scanDirectory(dir.path);
      expect(songs, hasLength(1));
      expect(songs.single.title, 'Wav Title');
      expect(songs.single.artist, 'Wav Artist');
      expect(songs.single.album, 'Wav Album');
      expect(songs.single.year, 2021);
      expect(songs.single.duration, const Duration(seconds: 1));
    });

    test('scanDirectory reads moov for an M4A payload named .mp3', () async {
      final dir = await Directory.systemTemp.createTemp('phoenix_meta_test_');
      addTearDown(() async {
        try {
          await dir.delete(recursive: true);
        } catch (_) {
          // Best-effort cleanup.
        }
      });

      // ftyp + moov boxes, but with an .mp3 name: the scanner must
      // locate the moov by magic (not extension) so the duration
      // comes from mvhd instead of a bogus MP3 frame estimate.
      final bytes = BytesBuilder()
        ..add(_box('ftyp', [0, 0, 0, 0, ...'M4A isom'.codeUnits]).toList())
        ..add(_mp4Moov().toList());
      final file = File('${dir.path}${Platform.pathSeparator}track.mp3');
      await file.writeAsBytes(bytes.takeBytes());

      final songs = await LibraryScanner.scanDirectory(dir.path);
      expect(songs, hasLength(1));
      expect(songs.single.title, 'Mp4 Title');
      expect(songs.single.duration, const Duration(milliseconds: 30500));
    });
  });
}
