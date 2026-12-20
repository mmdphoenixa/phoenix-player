import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/services/online_lyrics_service.dart';

void main() {
  group('OnlineLyricsService.matchesQuery', () {
    test('accepts .lrk files (reported search miss)', () {
      expect(
        OnlineLyricsService.matchesQuery(
          'radiohead - exit music.lrk',
          'exit music',
          '',
        ),
        isTrue,
      );
    });

    test('accepts .lrc with artist and title tokens', () {
      expect(
        OnlineLyricsService.matchesQuery(
          'Radiohead - Exit Music.lrc',
          'Exit Music',
          'Radiohead',
        ),
        isTrue,
      );
      expect(
        OnlineLyricsService.matchesQuery(
          'lyrics/Radiohead - Exit Music.lrc',
          'exit music',
          'radiohead',
        ),
        isTrue,
      );
    });

    test('rejects missing words and wrong extensions', () {
      expect(
        OnlineLyricsService.matchesQuery('hello.lrc', 'goodbye', ''),
        isFalse,
      );
      expect(
        OnlineLyricsService.matchesQuery('exit music.txt', 'exit music', ''),
        isFalse,
      );
      expect(
        OnlineLyricsService.matchesQuery('exit music.lrc', '', ''),
        isFalse,
      );
    });

    test('unicode (Persian) names match token-wise', () {
      expect(
        OnlineLyricsService.matchesQuery(
          'موزیکدل - آهنگ.lrc',
          'آهنگ',
          'موزیکدل',
        ),
        isTrue,
      );
    });
  });
}
