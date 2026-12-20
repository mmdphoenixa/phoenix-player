import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/widgets/brand_icons.dart';

void main() {
  group('brand glyph path parsing', () {
    final cases = <String, String>{
      'github': kGithubPathData,
      'telegram': kTelegramPathData,
      'instagram': kInstagramPathData,
    };

    for (final entry in cases.entries) {
      test('${entry.key} path bounds stay inside the 24x24 viewBox', () {
        final bounds = parseBrandGlyphPath(entry.value).getBounds();
        expect(bounds.left, greaterThanOrEqualTo(-0.5), reason: entry.key);
        expect(bounds.top, greaterThanOrEqualTo(-0.5), reason: entry.key);
        expect(bounds.right, lessThanOrEqualTo(24.5), reason: entry.key);
        expect(bounds.bottom, lessThanOrEqualTo(24.5), reason: entry.key);
        // A real glyph spans most of the viewBox (not a degenerate
        // single point/line from a misparsed command stream).
        expect(bounds.width, greaterThan(20), reason: entry.key);
        expect(bounds.height, greaterThan(20), reason: entry.key);
      });
    }
  });
}
