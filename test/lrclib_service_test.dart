import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/online_lyrics_service.dart';

void main() {
  group('OnlineLyricsService.buildSearchUri', () {
    test('sends title, artist and album when all are present', () {
      final uri = OnlineLyricsService.buildSearchUri(
        title: 'Exit Music',
        artist: 'Radiohead',
        album: 'OK Computer',
      );
      expect(uri.scheme, 'https');
      expect(uri.host, 'lrclib.net');
      expect(uri.path, '/api/search');
      expect(uri.queryParameters, {
        'track_name': 'Exit Music',
        'artist_name': 'Radiohead',
        'album_name': 'OK Computer',
      });
    });

    test('omits empty fields entirely', () {
      final uri = OnlineLyricsService.buildSearchUri(
        title: 'Exit Music',
        artist: '  ',
        album: '',
      );
      expect(uri.queryParameters, {'track_name': 'Exit Music'});
    });

    test('trims surrounding whitespace before sending', () {
      final uri = OnlineLyricsService.buildSearchUri(
        title: '  Exit Music  ',
        artist: ' Radiohead ',
        album: ' OK Computer ',
      );
      expect(uri.queryParameters['track_name'], 'Exit Music');
      expect(uri.queryParameters['artist_name'], 'Radiohead');
      expect(uri.queryParameters['album_name'], 'OK Computer');
    });

    test('falls back to q when the title is empty', () {
      final uri = OnlineLyricsService.buildSearchUri(
        title: '',
        artist: 'Radiohead',
        album: 'OK Computer',
      );
      expect(uri.queryParameters, {
        'artist_name': 'Radiohead',
        'album_name': 'OK Computer',
        'q': 'Radiohead OK Computer',
      });
    });

    test('all fields empty produces no parameters', () {
      final uri = OnlineLyricsService.buildSearchUri(
        title: ' ',
        artist: '',
        album: '',
      );
      expect(uri.queryParameters, isEmpty);
    });
  });

  group('OnlineLyricsService.parseSearchResults', () {
    final body = jsonEncode([
      {
        'id': 11064641,
        'trackName': 'exit music',
        'artistName': 'radiohead',
        'albumName': 'ok computer',
        'duration': 265.0,
        'instrumental': false,
        'syncedLyrics': '[00:23.73]Wake from your sleep',
        'plainLyrics': 'Wake from your sleep',
      },
      {
        'id': 42,
        'trackName': 'Plain Song',
        'artistName': 'Some Artist',
        'albumName': 'Some Album',
        'duration': 187.6,
        'instrumental': false,
        'syncedLyrics': null,
        'plainLyrics': 'only plain words',
      },
      {
        'id': 43,
        'trackName': 'Instrumental Cut',
        'artistName': 'Some Artist',
        'albumName': 'Some Album',
        'duration': 200,
        'instrumental': true,
        'syncedLyrics': '[00:01.00]not real lyrics',
        'plainLyrics': null,
      },
      {
        'id': 44,
        'trackName': 'Empty Record',
        'artistName': 'Some Artist',
        'albumName': 'Some Album',
        'duration': 200,
        'instrumental': false,
        'syncedLyrics': '  ',
        'plainLyrics': null,
      },
    ]);

    test('keeps synced and plain records in server order, skips the rest', () {
      final results = OnlineLyricsService.parseSearchResults(body);
      expect(results, hasLength(2));
      expect(results[0].id, 11064641);
      expect(results[0].trackName, 'exit music');
      expect(results[0].artistName, 'radiohead');
      expect(results[0].albumName, 'ok computer');
      expect(results[0].durationSeconds, 265);
      expect(results[0].hasSyncedLyrics, isTrue);
      expect(results[0].installText, contains('Wake from your sleep'));
      expect(results[1].trackName, 'Plain Song');
      expect(results[1].durationSeconds, 188);
      expect(results[1].hasSyncedLyrics, isFalse);
      expect(results[1].installText, 'only plain words');
    });

    test('invalid or non-list bodies yield no results', () {
      expect(OnlineLyricsService.parseSearchResults('not json'), isEmpty);
      expect(
        OnlineLyricsService.parseSearchResults('{"statusCode":404}'),
        isEmpty,
      );
      expect(OnlineLyricsService.parseSearchResults('[]'), isEmpty);
    });
  });
}
