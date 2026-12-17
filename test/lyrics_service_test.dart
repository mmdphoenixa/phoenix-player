import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/data/library.dart';
import 'package:phoenix_player/services/lyrics_service.dart';

void main() {
  group('LyricsService.parseLyrics — synced LRC', () {
    test('parses [mm:ss.xx] timestamps', () {
      final data = LyricsService.parseLyrics(
        '[00:07.00]First line\n[00:12.50]Second line\n',
      );
      expect(data.synced, isTrue);
      expect(data.lines, hasLength(2));
      expect(data.lines[0].time, const Duration(seconds: 7));
      expect(data.lines[0].text, 'First line');
      expect(
        data.lines[1].time,
        const Duration(seconds: 12, milliseconds: 500),
      );
    });

    test('parses [mm:ss], one-digit and three-digit fractions', () {
      final data = LyricsService.parseLyrics(
        '[01:05]Whole minute\n[00:03.5]Tenths\n[00:04.125]Millis\n',
      );
      expect(data.lines[0].time, const Duration(milliseconds: 3500));
      expect(data.lines[1].time, const Duration(milliseconds: 4125));
      expect(data.lines[2].time, const Duration(seconds: 65));
    });

    test('splits a line with multiple timestamps', () {
      final data = LyricsService.parseLyrics('[00:10.00][00:20.00]Chorus\n');
      expect(data.lines, hasLength(2));
      expect(data.lines.map((l) => l.time.inSeconds), [10, 20]);
      expect(data.lines.every((l) => l.text == 'Chorus'), isTrue);
    });

    test('drops metadata tags and applies [offset:] clamped at zero', () {
      final data = LyricsService.parseLyrics(
        '[ti:Some Title]\n[ar:Some Artist]\n[offset:-12000]\n'
        '[00:05.00]Early\n[00:20.00]Later\n',
      );
      expect(data.synced, isTrue);
      expect(data.lines, hasLength(2));
      expect(data.lines[0].text, 'Early');
      expect(data.lines[0].time, Duration.zero);
      expect(data.lines[1].time, const Duration(seconds: 8));
    });

    test('sorts out-of-order lines by time', () {
      final data = LyricsService.parseLyrics(
        '[00:30.00]Third\n[00:10.00]First\n[00:20.00]Second\n',
      );
      expect(data.lines.map((l) => l.text), ['First', 'Second', 'Third']);
    });

    test('handles CRLF and invalid tags without showing them as text', () {
      final data = LyricsService.parseLyrics(
        '[00:75.00]Not a real time\r\n[not-a-time]Kept as plain\r\n'
        '[00:02.00]Synced\r\n',
      );
      // A synced result must not contain the garbage from invalid lines.
      expect(data.synced, isTrue);
      expect(data.lines, hasLength(1));
      expect(data.lines.single.text, 'Synced');
    });

    test('keeps empty-text timestamp lines (instrumental breaks)', () {
      final data = LyricsService.parseLyrics(
        '[00:01.00]Before\n[00:05.00]\n[00:09.00]After\n',
      );
      expect(data.lines, hasLength(3));
      expect(data.lines[1].text, isEmpty);
    });
  });

  group('LyricsService.parseLyrics — plain text', () {
    test('text without timestamps is unsynced', () {
      final data = LyricsService.parseLyrics('Line one\nLine two\n');
      expect(data.synced, isFalse);
      expect(data.lines.map((l) => l.text), ['Line one', 'Line two']);
    });

    test('metadata-only / blank input yields no lines', () {
      expect(LyricsService.parseLyrics('').isEmpty, isTrue);
      expect(LyricsService.parseLyrics('  \n\n').isEmpty, isTrue);
      expect(
        LyricsService.parseLyrics('[ti:Only Title]\n[ar:Only Artist]\n')
            .isEmpty,
        isTrue,
      );
    });

    test('invalid timestamp tag is stripped from plain text', () {
      final data = LyricsService.parseLyrics('[00:99.99]Hello\n');
      expect(data.synced, isFalse);
      expect(data.lines.single.text, 'Hello');
    });
  });

  group('loadForSong without a sidecar file', () {
    test('a track with no file path gets no invented lyrics', () async {
      const local = Song(
        id: 'track-1',
        title: 'Local Track',
        artist: 'Someone',
        album: 'Somewhere',
        duration: Duration(minutes: 3),
        art: artNightBloom,
        trackNo: 0,
      );
      expect(await LyricsService.loadForSong(local), isNull);
    });

    test('missing sidecar files yield null (empty state)', () async {
      const local = Song(
        id: r'C:\Music\someone - local track.mp3',
        title: 'Local Track',
        artist: 'Someone',
        album: 'Somewhere',
        duration: Duration(minutes: 3),
        art: artNightBloom,
        trackNo: 0,
        filePath: r'C:\Music\someone - local track.mp3',
      );
      expect(await LyricsService.loadForSong(local), isNull);
    });
  });

  group('lyricIndexFor', () {
    const lines = [
      LyricLine(Duration(seconds: 10), 'a'),
      LyricLine(Duration(seconds: 20), 'b'),
      LyricLine(Duration(seconds: 30), 'c'),
    ];

    test('before the first line is -1, boundaries are inclusive', () {
      expect(lyricIndexFor(lines, const Duration(seconds: 9)), -1);
      expect(lyricIndexFor(lines, const Duration(seconds: 10)), 0);
      expect(lyricIndexFor(lines, const Duration(seconds: 29)), 1);
      expect(lyricIndexFor(lines, const Duration(seconds: 90)), 2);
    });
  });

  test('sidecar candidates keep the audio base name', () {
    final candidates = LyricsService.sidecarCandidates(r'C:\Music\song.mp3');
    expect(candidates[0].endsWith('song.lrc'), isTrue);
    expect(candidates[1].endsWith('song.txt'), isTrue);
  });
}
