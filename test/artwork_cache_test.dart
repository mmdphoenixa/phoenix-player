import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/data/library.dart';
import 'package:phoenix_player/widgets/artwork.dart';

void main() {
  // The generated-cover picture cache holds at most 256 recorded
  // pictures. Eviction must never dispose a picture a live painter
  // still references (use-after-dispose in the rasterizer); evicted
  // pictures are retired and disposed only after further churn.
  // This pumps well past the cap, then re-requests the very first
  // cover, and asserts the tree stays healthy throughout.
  testWidgets('artwork picture cache survives heavy eviction churn', (
    tester,
  ) async {
    ArtSpec specFor(int seed) => ArtSpec(
      colors: const [
        Color(0xFF102030),
        Color(0xFF405060),
        Color(0xFF708090),
        Color(0xFFA0B0C0),
      ],
      motif: ArtMotif.bloom,
      seed: seed,
    );

    Widget appFor(ArtSpec spec) => MaterialApp(
      home: Scaffold(
        body: SizedBox(width: 80, height: 80, child: Artwork(spec: spec)),
      ),
    );

    final first = specFor(0);
    await tester.pumpWidget(appFor(first));
    await tester.pump();
    expect(find.byType(Artwork), findsOneWidget);

    // 300 distinct covers: cache cap (256) is exceeded, forcing many
    // evictions (and retirements) while frames keep referencing the
    // previously pumped pictures.
    for (var i = 1; i <= 300; i++) {
      await tester.pumpWidget(appFor(specFor(i)));
    }
    expect(tester.takeException(), isNull);

    // The first cover was evicted long ago: re-requesting it must
    // re-record cleanly (cache miss), not resurrect a disposed
    // picture.
    await tester.pumpWidget(appFor(first));
    await tester.pump();
    expect(find.byType(Artwork), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
