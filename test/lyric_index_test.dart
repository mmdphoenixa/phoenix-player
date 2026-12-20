import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/data/library.dart';

LyricLine at(int seconds) =>
    LyricLine(Duration(seconds: seconds), 'line $seconds');

void main() {
  group('lyricIndexFor (binary search over sorted lines)', () {
    final lines = [at(0), at(5), at(12), at(30), at(30), at(47)];

    test('empty and before-first positions yield -1', () {
      expect(lyricIndexFor(const [], Duration.zero), -1);
      expect(lyricIndexFor(lines, const Duration(seconds: -1)), -1);
      expect(lyricIndexFor([at(10)], Duration.zero), -1);
    });

    test('exact, between and past-end positions match a linear scan', () {
      int linear(Duration pos) {
        var current = -1;
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].time <= pos) {
            current = i;
          } else {
            break;
          }
        }
        return current;
      }

      for (var s = -2; s <= 60; s++) {
        final pos = Duration(seconds: s);
        expect(lyricIndexFor(lines, pos), linear(pos), reason: 'second=$s');
      }
    });

    test('duplicate timestamps resolve to the last duplicate', () {
      expect(lyricIndexFor(lines, const Duration(seconds: 30)), 4);
      expect(lyricIndexFor(lines, const Duration(seconds: 29)), 2);
    });
  });
}
