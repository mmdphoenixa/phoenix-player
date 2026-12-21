import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/library.dart';

/// Renders Phoenix-style square cover art from an [ArtSpec]. Everything is painted
/// locally, so the library works offline and stays crisp at any size.
///
/// Generated covers use a deliberately simple design — a two-tone gradient,
/// one flat disc with a ring, one accent dot and a bottom band (about five
/// draw calls total). Recorded pictures are shared through
/// [_ArtworkPictureCache]: the whole scanned library draws from a small set
/// of [ArtSpec] palettes, so each distinct cover is recorded once at 512x512
/// and reused by every tile, instead of re-recording per widget instance.
/// (Earlier, richer motifs — blur blobs, film grain, vignettes — plus 512px
/// rasterized textures per cover made fast scrolling visibly jank.)
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.spec,
    this.borderRadius = BorderRadius.zero,
    this.showGloss = true,
  });

  final ArtSpec spec;
  final BorderRadius borderRadius;

  /// Kept for API compatibility; the simplified generated covers paint no
  /// gloss overlay.
  final bool showGloss;

  @override
  Widget build(BuildContext context) {
    final bytes = spec.imageBytes;
    // Built lazily: tracks with embedded art never need the generated
    // 512x512 cover recorded (previously every such tile paid that sync
    // recording cost on first build even though the image replaced it).
    Widget generated() => CustomPaint(
      painter: _CachedArtworkPainter(
        picture: _ArtworkPictureCache.get(spec, showGloss),
      ),
      isComplex: true,
      willChange: false,
      child: const SizedBox.expand(),
    );
    // No inner RepaintBoundary (list rows already isolate repaints at the
    // row/card level; a nested boundary per tile forced an extra layer
    // allocation for every cover entering the viewport during scroll)
    // and no LayoutBuilder/MediaQuery lookup per tile: decoding is bound
    // to a fixed 384px width (Dopamine bounds cached covers to 360px),
    // which covers list tiles, cards and detail covers at desktop pixel
    // ratios with negligible quality loss.
    return ClipRRect(
      borderRadius: borderRadius,
      child: (bytes == null || bytes.isEmpty)
          ? generated()
          : SizedBox.expand(
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: 384,
                errorBuilder: (context, error, stackTrace) => generated(),
              ),
            ),
    );
  }
}

/// Shared, bounded cache of recorded cover pictures.
class _ArtworkPictureCache {
  _ArtworkPictureCache._();

  static const int _maxEntries = 256;
  static const double _size = 512;

  static final Map<(ArtSpec, bool), ui.Picture> _cache = {};
  static final Map<(ArtSpec, ArtSpec, ArtSpec, ArtSpec), ui.Picture>
  _mosaicCache = {};

  /// Pictures evicted from the caches, awaiting disposal. A picture
  /// handed to a painter may still be referenced by the current
  /// frame tree at eviction time; disposing it immediately risks
  /// use-after-dispose in the rasterizer. Retirement is deferred
  /// until 64 further evictions have pushed it out of the retired
  /// list — by then every frame that referenced it has long been
  /// replaced. Bounded: at most [_maxRetired] pictures are retained.
  static final List<ui.Picture> _retired = [];
  static const int _maxRetired = 64;

  static void _retire(ui.Picture picture) {
    _retired.add(picture);
    while (_retired.length > _maxRetired) {
      _retired.removeAt(0).dispose();
    }
  }

  static void _put<K>(Map<K, ui.Picture> cache, K key, ui.Picture picture) {
    // Evict oldest entries one at a time (insertion order) instead of
    // disposing the whole cache, which caused a full re-record hitch
    // every time the bound was reached during scrolling. Evicted
    // pictures are retired (deferred disposal), never disposed while
    // a painter may still reference them — see _retire.
    while (cache.length >= _maxEntries && cache.isNotEmpty) {
      final evicted = cache.remove(cache.keys.first);
      if (evicted != null) _retire(evicted);
    }
    cache[key] = picture;
  }

  static ui.Picture get(ArtSpec spec, bool showGloss) {
    final key = (spec, showGloss);
    final hit = _cache[key];
    if (hit != null) return hit;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, _size, _size));
    _ArtworkPainter(
      spec: spec,
      showGloss: showGloss,
    ).paint(canvas, const Size(_size, _size));
    final picture = recorder.endRecording();
    _put(_cache, key, picture);
    return picture;
  }

  /// Mosaic of exactly 4 covers (4096-combination space, in practice a
  /// handful of playlist covers).
  static ui.Picture getMosaic(List<ArtSpec> covers) {
    assert(covers.length == 4);
    final key = (covers[0], covers[1], covers[2], covers[3]);
    final hit = _mosaicCache[key];
    if (hit != null) return hit;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, _size, _size));
    const half = _size / 2;
    for (var i = 0; i < 4; i++) {
      final x = (i % 2) * half;
      final y = (i ~/ 2) * half;
      canvas.save();
      canvas.translate(x, y);
      canvas.clipRect(Rect.fromLTWH(0, 0, half, half));
      _ArtworkPainter(
        spec: covers[i],
        showGloss: false,
      ).paint(canvas, const Size(half, half));
      canvas.restore();
    }
    final picture = recorder.endRecording();
    _put(_mosaicCache, key, picture);
    return picture;
  }
}

class _CachedArtworkPainter extends CustomPainter {
  const _CachedArtworkPainter({required this.picture});
  final ui.Picture? picture;

  @override
  void paint(Canvas canvas, Size size) {
    if (picture != null) {
      final scale = size.width / 512;
      canvas.scale(scale, scale);
      canvas.drawPicture(picture!);
    }
  }

  @override
  bool shouldRepaint(covariant _CachedArtworkPainter oldDelegate) =>
      oldDelegate.picture != picture;
}

/// A 2x2 cover collage used for playlists.
class MosaicArtwork extends StatelessWidget {
  const MosaicArtwork({
    super.key,
    required this.specs,
    this.borderRadius = BorderRadius.zero,
  });

  final List<ArtSpec> specs;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final covers = <ArtSpec>[
      for (var i = 0; i < 4; i++)
        specs.isEmpty ? artNightBloom : specs[i % specs.length],
    ];
    // Real embedded covers (any quadrant) render as actual images.
    if (covers.any((c) => c.imageBytes != null && c.imageBytes!.isNotEmpty)) {
      return RepaintBoundary(
        child: ClipRRect(
          borderRadius: borderRadius,
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: Artwork(spec: covers[0])),
                    Expanded(child: Artwork(spec: covers[1])),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: Artwork(spec: covers[2])),
                    Expanded(child: Artwork(spec: covers[3])),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: borderRadius,
        child: CustomPaint(
          painter: _CachedMosaicPainter(
            picture: _ArtworkPictureCache.getMosaic(covers),
          ),
          isComplex: true,
          willChange: false,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _CachedMosaicPainter extends CustomPainter {
  const _CachedMosaicPainter({required this.picture});
  final ui.Picture? picture;

  @override
  void paint(Canvas canvas, Size size) {
    if (picture != null) {
      final scale = size.width / 512;
      canvas.scale(scale, scale);
      canvas.drawPicture(picture!);
    }
  }

  @override
  bool shouldRepaint(covariant _CachedMosaicPainter oldDelegate) =>
      oldDelegate.picture != picture;
}

/// The simple generated cover: two-tone gradient, one flat disc with a
/// ring, a small accent dot and a bottom band. Position/size vary by
/// [ArtSpec.seed] so palettes read as distinct covers without any blur,
/// grain, or per-pixel work (see the class doc on [Artwork]).
class _ArtworkPainter extends CustomPainter {
  const _ArtworkPainter({required this.spec, required this.showGloss});

  final ArtSpec spec;

  /// Accepted for cache-key compatibility; no gloss is painted anymore.
  final bool showGloss;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final colors = spec.colors;
    Color at(int i) => i < colors.length ? colors[i] : colors.first;
    final rect = Offset.zero & size;
    final rnd = math.Random(spec.seed);

    // Flat two-tone diagonal split (solid fills only — no shaders, so
    // rasterization stays cheap at every display size).
    canvas.drawRect(rect, Paint()..color = at(0));
    final split = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.55)
      ..lineTo(0, h * 0.25)
      ..close();
    canvas.drawPath(split, Paint()..color = at(1));

    // One large flat disc with a ring; placement varies by seed.
    final center = Offset(
      w * (0.3 + rnd.nextDouble() * 0.4),
      h * (0.32 + rnd.nextDouble() * 0.36),
    );
    final radius = w * (0.26 + rnd.nextDouble() * 0.12);
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = at(2).withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      center,
      radius * 0.66,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.022
        ..color = at(3).withValues(alpha: 0.95),
    );

    // Small accent dot in the opposite corner.
    final dot = Offset(
      w * (center.dx > w / 2 ? 0.18 : 0.82),
      h * (center.dy > h / 2 ? 0.16 : 0.84),
    );
    canvas.drawCircle(dot, w * 0.05, Paint()..color = at(3));

    // Bottom diagonal band.
    final band = Path()
      ..moveTo(0, h)
      ..lineTo(w, h * 0.8)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(band, Paint()..color = at(0).withValues(alpha: 0.35));
  }

  @override
  bool shouldRepaint(covariant _ArtworkPainter oldDelegate) =>
      oldDelegate.spec != spec || oldDelegate.showGloss != showGloss;
}
