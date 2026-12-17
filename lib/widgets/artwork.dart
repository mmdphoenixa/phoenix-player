import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/library.dart';

/// Renders Lark-style square cover art from an [ArtSpec]. Everything is painted
/// locally, so the library works offline and stays crisp at any size.
///
/// Recorded pictures are shared through [_ArtworkPictureCache]: the whole
/// scanned library draws from a small set of [ArtSpec] palettes, so each
/// distinct cover is recorded once at 512x512 and reused by every tile,
/// instead of re-recording per widget instance (the dominant scroll cost).
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.spec,
    this.borderRadius = BorderRadius.zero,
    this.showGloss = true,
  });

  final ArtSpec spec;
  final BorderRadius borderRadius;
  final bool showGloss;

  @override
  Widget build(BuildContext context) {
    final bytes = spec.imageBytes;
    // Built lazily: tracks with embedded art never need the generated
    // 512x512 motif recorded (previously every such tile paid that sync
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

  static void _put<K>(Map<K, ui.Picture> cache, K key, ui.Picture picture) {
    // Evict oldest entries one at a time (insertion order) instead of
    // disposing the whole cache, which caused a full re-record hitch
    // every time the bound was reached during scrolling.
    while (cache.length >= _maxEntries && cache.isNotEmpty) {
      final oldestKey = cache.keys.first;
      cache.remove(oldestKey)?.dispose();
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

class _ArtworkPainter extends CustomPainter {
  const _ArtworkPainter({required this.spec, required this.showGloss});

  final ArtSpec spec;
  final bool showGloss;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final rnd = math.Random(spec.seed);
    final colors = spec.colors;
    final rect = Offset.zero & size;

    final background = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [colors[0], colors[1]],
      ).createShader(rect);
    canvas.drawRect(rect, background);

    switch (spec.motif) {
      case ArtMotif.sun:
        _sun(canvas, size, colors, rnd);
      case ArtMotif.wave:
        _wave(canvas, size, colors, rnd);
      case ArtMotif.bloom:
        _bloom(canvas, size, colors, rnd);
      case ArtMotif.orbit:
        _orbit(canvas, size, colors, rnd);
      case ArtMotif.prism:
        _prism(canvas, size, colors, rnd);
      case ArtMotif.grid:
        _grid(canvas, size, colors, rnd);
      case ArtMotif.horizon:
        _horizon(canvas, size, colors, rnd);
      case ArtMotif.rain:
        _rain(canvas, size, colors, rnd);
      case ArtMotif.haze:
        _haze(canvas, size, colors, rnd);
      case ArtMotif.rings:
        _rings(canvas, size, colors, rnd);
      case ArtMotif.blobs:
        _blobs(canvas, size, colors, rnd);
      case ArtMotif.arch:
        _arch(canvas, size, colors, rnd);
    }

    if (showGloss) {
      final gloss = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.center,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(rect);
      canvas.drawRect(rect, gloss);
    }

    final vignette = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.82,
        colors: [
          Colors.transparent,
          Colors.black.withValues(
            alpha: colors[0].computeLuminance() > 0.72 ? 0.16 : 0.30,
          ),
        ],
        stops: const [0.55, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vignette);

    // Film grain keeps the flat vector artwork from looking sterile.
    final grain = Paint();
    final dots = (w * h / 640).clamp(70, 520).toInt();
    for (var i = 0; i < dots; i++) {
      final isLight = i.isEven;
      grain.color = (isLight ? Colors.white : Colors.black).withValues(
        alpha: isLight ? 0.055 : 0.045,
      );
      final radius = (w / 300) * (0.35 + rnd.nextDouble());
      canvas.drawCircle(
        Offset(rnd.nextDouble() * w, rnd.nextDouble() * h),
        radius,
        grain,
      );
    }
  }

  void _sun(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [c[2], c[1], c[0]],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    final center = Offset(w * 0.5, h * 0.48);
    final radius = w * 0.27;
    canvas.drawCircle(
      center,
      radius * 1.7,
      Paint()
        ..shader = RadialGradient(
          colors: [c[3].withValues(alpha: 0.55), c[3].withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius * 1.7)),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[3], c[2]],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    final line = Paint()
      ..color = c[0].withValues(alpha: 0.28)
      ..strokeWidth = math.max(1, w * 0.006);
    for (var i = 0; i < 9; i++) {
      final y = h * (0.58 + i * 0.045);
      canvas.drawLine(Offset(0, y), Offset(w, y), line);
    }

    final hill = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.72)
      ..quadraticBezierTo(w * 0.3, h * 0.62, w * 0.58, h * 0.75)
      ..quadraticBezierTo(w * 0.82, h * 0.86, w, h * 0.72)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(hill, Paint()..color = c[0].withValues(alpha: 0.88));

    final hill2 = Path()
      ..moveTo(0, h)
      ..lineTo(0, h * 0.88)
      ..quadraticBezierTo(w * 0.4, h * 0.78, w * 0.66, h * 0.9)
      ..quadraticBezierTo(w * 0.84, h * 0.97, w, h * 0.85)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(hill2, Paint()..color = c[0].withValues(alpha: 0.7));

    final bird = Paint()
      ..color = c[3].withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, w * 0.008);
    for (var i = 0; i < 3; i++) {
      final dx = w * (0.2 + rnd.nextDouble() * 0.6);
      final dy = h * (0.16 + rnd.nextDouble() * 0.22);
      final p = Path()
        ..moveTo(dx - w * 0.025, dy)
        ..quadraticBezierTo(dx - w * 0.012, dy - h * 0.018, dx, dy)
        ..quadraticBezierTo(dx + w * 0.012, dy - h * 0.018, dx + w * 0.025, dy);
      canvas.drawPath(p, bird);
    }
  }

  void _wave(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.5, -0.6),
        radius: 0.9,
        colors: [c[3].withValues(alpha: 0.5), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);

    for (var i = 0; i < 5; i++) {
      final y = h * (0.26 + i * 0.12);
      final amp = h * (0.07 - i * 0.008);
      final path = Path()..moveTo(-w * 0.1, y);
      path.cubicTo(w * 0.18, y - amp, w * 0.32, y + amp, w * 0.52, y);
      path.cubicTo(
        w * 0.7,
        y - amp,
        w * 0.84,
        y + amp * 1.2,
        w * 1.1,
        y - amp * 0.2,
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = h * (0.045 - i * 0.004)
          ..color = c[(i + 2) % 4].withValues(alpha: 0.34 + i * 0.09),
      );
    }

    final dot = Offset(w * 0.78, h * 0.22);
    canvas.drawCircle(
      dot,
      w * 0.15,
      Paint()
        ..shader = LinearGradient(colors: [c[3], c[2]])
            .createShader(Rect.fromCircle(center: dot, radius: w * 0.15)),
    );
    canvas.drawCircle(
      dot,
      w * 0.05,
      Paint()..color = c[0].withValues(alpha: 0.75),
    );
  }

  void _bloom(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.5, h * 0.48);
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [c[2].withValues(alpha: 0.7), Colors.transparent],
      ).createShader(Rect.fromCircle(center: center, radius: w * 0.62));
    canvas.drawCircle(center, w * 0.62, glow);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    for (var i = 0; i < 7; i++) {
      canvas.save();
      canvas.rotate(i * (math.pi * 2 / 7) + 0.2);
      final petal = Rect.fromCenter(
        center: Offset(0, -h * 0.23),
        width: w * (0.24 + rnd.nextDouble() * 0.08),
        height: h * 0.44,
      );
      canvas.drawOval(
        petal,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [c[3].withValues(alpha: 0.7), c[2].withValues(alpha: 0.25)],
          ).createShader(petal),
      );
      canvas.restore();
    }
    canvas.restore();

    canvas.drawCircle(
      center,
      w * 0.12,
      Paint()..color = c[1].withValues(alpha: 0.95),
    );
    canvas.drawCircle(center, w * 0.06, Paint()..color = c[3]);
    canvas.drawCircle(
      center,
      w * 0.33,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, w * 0.004)
        ..color = c[3].withValues(alpha: 0.4),
    );
  }

  void _orbit(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.46, h * 0.5);

    final stars = Paint()..color = c[3].withValues(alpha: 0.75);
    for (var i = 0; i < 40; i++) {
      canvas.drawCircle(
        Offset(rnd.nextDouble() * w, rnd.nextDouble() * h),
        (w / 260) * (0.4 + rnd.nextDouble()),
        stars,
      );
    }

    canvas.drawCircle(
      center,
      w * 0.34,
      Paint()
        ..shader = RadialGradient(
          colors: [c[2].withValues(alpha: 0.0), c[2].withValues(alpha: 0.55)],
          stops: const [0.72, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: w * 0.34)),
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.36);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.94, height: h * 0.46),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, w * 0.008)
        ..color = c[3].withValues(alpha: 0.55),
    );
    canvas.restore();

    final planet = Offset(w * 0.66, h * 0.34);
    canvas.drawCircle(
      planet,
      w * 0.11,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.4, -0.5),
          colors: [c[3], c[2]],
        ).createShader(Rect.fromCircle(center: planet, radius: w * 0.11)),
    );
    canvas.drawCircle(
      Offset(w * 0.31, h * 0.67),
      w * 0.032,
      Paint()..color = c[1],
    );
    canvas.drawCircle(
      center,
      w * 0.025,
      Paint()..color = c[3].withValues(alpha: 0.85),
    );
  }

  void _prism(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final top = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.72, 0)
      ..lineTo(w * 0.3, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(top, Paint()..color = c[1]);

    final right = Path()
      ..moveTo(w * 0.72, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.62)
      ..lineTo(w * 0.47, h)
      ..lineTo(w * 0.3, h)
      ..close();
    canvas.drawPath(
      right,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [c[3], c[2]],
        ).createShader(Offset.zero & size),
    );

    final beam = Path()
      ..moveTo(w * 0.24, h)
      ..lineTo(w * 0.5, h * 0.72)
      ..lineTo(w * 0.58, h * 0.78)
      ..lineTo(w * 0.4, h)
      ..close();
    canvas.drawPath(beam, Paint()..color = c[1].withValues(alpha: 0.5));

    final spark = Paint()
      ..color = c[3].withValues(alpha: 0.85)
      ..strokeWidth = math.max(1, w * 0.006)
      ..strokeCap = StrokeCap.round;
    final sx = w * 0.68;
    final sy = h * 0.3;
    canvas.drawLine(
      Offset(sx - w * 0.06, sy),
      Offset(sx + w * 0.06, sy),
      spark,
    );
    canvas.drawLine(
      Offset(sx, sy - h * 0.06),
      Offset(sx, sy + h * 0.06),
      spark,
    );
    canvas.drawCircle(
      Offset(w * 0.27, h * 0.28),
      w * 0.03,
      Paint()..color = c[2],
    );
  }

  void _grid(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    canvas.save();
    canvas.translate(w * 0.5, h * 0.5);
    canvas.rotate(0.32);
    final line = Paint()
      ..color = c[0].withValues(alpha: 0.09)
      ..strokeWidth = math.max(1, w * 0.004);
    for (var i = -10; i <= 10; i++) {
      canvas.drawLine(
        Offset(i * w * 0.1, -h),
        Offset(i * w * 0.1, h * 2),
        line,
      );
      canvas.drawLine(
        Offset(-w, i * h * 0.1),
        Offset(w * 2, i * h * 0.1),
        line,
      );
    }
    canvas.restore();

    final sun = Offset(w * 0.34, h * 0.36);
    canvas.drawCircle(
      sun,
      w * 0.3,
      Paint()
        ..shader = RadialGradient(colors: [c[3], c[3].withValues(alpha: 0.35)])
            .createShader(Rect.fromCircle(center: sun, radius: w * 0.3)),
    );

    final plane = Path()
      ..moveTo(w * 0.48, h * 0.5)
      ..lineTo(w * 0.9, h * 0.31)
      ..lineTo(w * 0.62, h * 0.72)
      ..lineTo(w * 0.58, h * 0.56)
      ..close();
    canvas.drawPath(plane, Paint()..color = c[0].withValues(alpha: 0.9));
    final fold = Path()
      ..moveTo(w * 0.58, h * 0.56)
      ..lineTo(w * 0.9, h * 0.31)
      ..lineTo(w * 0.62, h * 0.72)
      ..close();
    canvas.drawPath(fold, Paint()..color = c[2].withValues(alpha: 0.65));

    final plane2 = Path()
      ..moveTo(w * 0.12, h * 0.8)
      ..lineTo(w * 0.36, h * 0.71)
      ..lineTo(w * 0.21, h * 0.9)
      ..lineTo(w * 0.18, h * 0.82)
      ..close();
    canvas.drawPath(plane2, Paint()..color = c[0].withValues(alpha: 0.55));
  }

  void _horizon(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [c[0], c[1], c[3]],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);

    final sunCenter = Offset(w * 0.52, h * 0.52);
    canvas.drawCircle(
      sunCenter,
      w * 0.19,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[3], c[2]],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: w * 0.19)),
    );

    final water = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [c[1].withValues(alpha: 0.65), c[0]],
      ).createShader(Rect.fromLTWH(0, h * 0.52, w, h * 0.48));
    canvas.drawRect(Rect.fromLTWH(0, h * 0.52, w, h * 0.48), water);

    final glint = Paint()
      ..color = c[3].withValues(alpha: 0.55)
      ..strokeWidth = math.max(1, w * 0.008)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 7; i++) {
      final y = h * (0.6 + i * 0.05);
      final half = w * (0.2 - i * 0.022);
      canvas.drawLine(
        Offset(w * 0.52 - half, y),
        Offset(w * 0.52 + half, y),
        glint,
      );
    }

    final island = Path()
      ..moveTo(w * 0.06, h * 0.86)
      ..quadraticBezierTo(w * 0.18, h * 0.72, w * 0.3, h * 0.86)
      ..close();
    canvas.drawPath(island, Paint()..color = c[0].withValues(alpha: 0.9));
  }

  void _rain(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final glowCenter = Offset(w * 0.62, h * 0.36);
    canvas.drawCircle(
      glowCenter,
      w * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [c[2].withValues(alpha: 0.65), Colors.transparent],
        ).createShader(Rect.fromCircle(center: glowCenter, radius: w * 0.42)),
    );

    final rain = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1, w * 0.0045);
    for (var i = 0; i < 28; i++) {
      final x = rnd.nextDouble() * w * 1.2 - w * 0.1;
      final y = rnd.nextDouble() * h;
      final len = h * (0.08 + rnd.nextDouble() * 0.16);
      rain.color = c[3].withValues(alpha: 0.12 + rnd.nextDouble() * 0.32);
      canvas.drawLine(Offset(x, y), Offset(x - len * 0.35, y + len), rain);
    }

    canvas.drawCircle(
      Offset(w * 0.7, h * 0.27),
      w * 0.14,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, w * 0.01)
        ..color = c[3].withValues(alpha: 0.5),
    );
    canvas.drawCircle(
      Offset(w * 0.26, h * 0.74),
      w * 0.02,
      Paint()..color = c[3],
    );
  }

  void _haze(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.08);
    final blobs = [
      (Offset(w * 0.26, h * 0.3), w * 0.44, c[2]),
      (Offset(w * 0.76, h * 0.24), w * 0.34, c[3]),
      (Offset(w * 0.62, h * 0.82), w * 0.5, c[1]),
      (Offset(w * 0.12, h * 0.82), w * 0.3, c[3]),
    ];
    for (final blob in blobs) {
      paint.color = blob.$3.withValues(alpha: 0.5);
      canvas.drawCircle(blob.$1, blob.$2, paint);
    }

    final line = Paint()
      ..color = c[3].withValues(alpha: 0.35)
      ..strokeWidth = math.max(1, w * 0.005);
    for (var i = 0; i < 4; i++) {
      final y = h * (0.2 + i * 0.2);
      canvas.drawLine(
        Offset(w * 0.12, y),
        Offset(w * 0.88, y - h * 0.05),
        line,
      );
    }
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.52),
      w * 0.06,
      Paint()
        ..color = c[3].withValues(alpha: 0.9)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.01),
    );
  }

  void _rings(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.42, h * 0.48);
    for (var i = 7; i >= 1; i--) {
      final radius = w * (0.06 + i * 0.065);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, w * 0.012)
          ..color = c[(i % 2 == 0) ? 3 : 2].withValues(alpha: 0.16 + i * 0.055),
      );
    }
    final disc = Offset(w * 0.72, h * 0.66);
    canvas.drawCircle(
      disc,
      w * 0.15,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.4, -0.5),
          colors: [c[3], c[1]],
        ).createShader(Rect.fromCircle(center: disc, radius: w * 0.15)),
    );
    canvas.drawCircle(
      disc,
      w * 0.035,
      Paint()..color = c[0].withValues(alpha: 0.6),
    );
    canvas.drawCircle(center, w * 0.07, Paint()..color = c[2]);
    canvas.drawCircle(center, w * 0.03, Paint()..color = c[3]);
  }

  void _blobs(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.05);
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.translate(
        w * (0.18 + rnd.nextDouble() * 0.64),
        h * (0.18 + rnd.nextDouble() * 0.64),
      );
      canvas.rotate(rnd.nextDouble() * math.pi);
      paint.color = c[(i + 1) % 4].withValues(alpha: 0.38);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: w * (0.32 + rnd.nextDouble() * 0.5),
          height: h * (0.18 + rnd.nextDouble() * 0.32),
        ),
        paint,
      );
      canvas.restore();
    }
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.5),
      w * 0.11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, w * 0.006)
        ..color = c[3].withValues(alpha: 0.55),
    );
  }

  void _arch(Canvas canvas, Size size, List<Color> c, math.Random rnd) {
    final w = size.width;
    final h = size.height;
    final base = Offset(w * 0.5, h * 0.86);
    for (var i = 0; i < 5; i++) {
      final radius = w * (0.42 - i * 0.075);
      final arch = Path()
        ..moveTo(base.dx - radius, base.dy)
        ..arcTo(
          Rect.fromCircle(center: base, radius: radius),
          math.pi,
          math.pi,
          false,
        )
        ..close();
      canvas.drawPath(
        arch,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.085
          ..color = c[(i + 1) % 4].withValues(alpha: i == 4 ? 0.9 : 0.65),
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.86, w, h * 0.14),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c[3].withValues(alpha: 0.0), c[0].withValues(alpha: 0.5)],
        ).createShader(Rect.fromLTWH(0, h * 0.86, w, h * 0.14)),
    );
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.16),
      w * 0.05,
      Paint()..color = c[3].withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _ArtworkPainter oldDelegate) =>
      oldDelegate.spec != spec || oldDelegate.showGloss != showGloss;
}
