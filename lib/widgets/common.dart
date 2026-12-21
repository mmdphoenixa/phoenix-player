import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../theme/phoenix_theme.dart';

/// Shared smooth-scrolling tuning for every scrollable surface (mouse
/// wheel / trackpad interpolation via silky_scroll). Desktop-tuned:
/// much shorter than the package default (1600ms — and even 900ms —
/// feels floaty/laggy under continuous wheel input) and no mobile
/// stretch-overscroll effect on Windows. 350ms still smooths wheel
/// steps without the trailing, "swimming" feel longer durations give
/// on a desktop pointer.
const silkyScrollConfig = SilkyScrollConfig(
  silkyScrollDuration: Duration(milliseconds: 350),
  animationCurve: Curves.easeOutCubic,
  enableStretchEffect: false,
);

/// Shared song-list sort options (index = persisted sort preference).
const kSongSortOptions = ['Title', 'Artist', 'Album', 'Duration', 'Date Added'];

/// Returns [source] sorted by the [kSongSortOptions] mode at [sort].
List<Song> sortSongsBy(List<Song> source, int sort) {
  final songs = List.of(source);
  switch (sort) {
    case 1:
      songs.sort((a, b) => a.artist.compareTo(b.artist));
    case 2:
      songs.sort((a, b) => a.album.compareTo(b.album));
    case 3:
      songs.sort((a, b) => a.duration.compareTo(b.duration));
    case 4:
      // "Date Added": newest scanned file (modified time) first.
      songs.sort((a, b) {
        final byDate = (b.addedAt ?? DateTime(0)).compareTo(
          a.addedAt ?? DateTime(0),
        );
        return byDate != 0 ? byDate : a.title.compareTo(b.title);
      });
    default:
      songs.sort((a, b) => a.title.compareTo(b.title));
  }
  return List.unmodifiable(songs);
}

/// Single-line text that scrolls horizontally (marquee loop) instead of
/// ellipsizing when it overflows its bounds — used for track titles in
/// the full and mini players so long names stay readable. Short text
/// renders as a plain [Text] with no animation.
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.textAlign = TextAlign.start,
    this.animate = true,
  });

  final String text;
  final TextStyle? style;
  final TextAlign textAlign;

  /// When false, overflowing text is ellipsized instead of scrolling
  /// (used by the full player's performance mode). Toggling this off
  /// at runtime stops and disposes the running animation.
  final bool animate;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with TickerProviderStateMixin {
  final ScrollController _controller = ScrollController();
  AnimationController? _anim;
  int _loopToken = 0;
  String? _loopKey;

  /// Memoized overflow measurement: the transparent TextPainter
  /// layout only reruns when text/style/width actually change,
  /// instead of on every parent rebuild.
  String? _layoutKey;
  bool _layoutOverflow = false;

  @override
  void dispose() {
    _loopToken++;
    _anim?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _maybeStart(String key, bool overflow) {
    if (key == _loopKey) return;
    _loopKey = key;
    final token = ++_loopToken;
    _anim?.dispose();
    _anim = null;
    if (!overflow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || token != _loopToken || !_controller.hasClients) {
        return;
      }
      final maxExtent = _controller.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      // One controller drives hold → linear scroll → hold; restarting
      // from 0 on completion loops seamlessly. Ticker-based (no
      // Timers), so widget disposal leaves nothing pending.
      final scrollMs = (maxExtent / 45 * 1000).clamp(200.0, 20000.0).round();
      final anim = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 1200 + scrollMs + 1200),
      );
      _anim = anim;
      final sequence = TweenSequence<double>([
        TweenSequenceItem(tween: ConstantTween<double>(0), weight: 1200),
        TweenSequenceItem(
          tween: Tween<double>(begin: 0, end: maxExtent),
          weight: scrollMs.toDouble(),
        ),
        TweenSequenceItem(
          tween: ConstantTween<double>(maxExtent),
          weight: 1200,
        ),
      ]);
      anim.addListener(() {
        if (mounted && token == _loopToken && _controller.hasClients) {
          _controller.jumpTo(sequence.evaluate(anim));
        }
      });
      anim.addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            mounted &&
            token == _loopToken) {
          anim.forward(from: 0);
        }
      });
      anim.forward();
    });
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Force the loop-start check to re-run when animation is toggled
    // (perf mode on/off), otherwise the memoized loop key would keep
    // the animation stopped after being re-enabled.
    if (oldWidget.animate != widget.animate) _loopKey = null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = widget.style ?? DefaultTextStyle.of(context).style;
        final measureKey =
            '${widget.text}|${constraints.maxWidth}|${style.fontSize}|'
            '${style.fontFamily}|${style.fontWeight}|${style.letterSpacing}';
        final bool overflow;
        if (measureKey == _layoutKey) {
          overflow = _layoutOverflow;
        } else {
          final painter = TextPainter(
            text: TextSpan(text: widget.text, style: style),
            maxLines: 1,
            textDirection: Directionality.of(context),
          )..layout(maxWidth: double.infinity);
          overflow = painter.width > constraints.maxWidth + 0.5;
          _layoutKey = measureKey;
          _layoutOverflow = overflow;
        }
        _maybeStart('$measureKey|$overflow', overflow && widget.animate);
        if (!overflow || !widget.animate) {
          return Text(
            widget.text,
            style: style,
            maxLines: 1,
            textAlign: widget.textAlign,
            overflow: overflow && !widget.animate
                ? TextOverflow.ellipsis
                : null,
          );
        }
        return SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Text(widget.text, style: style, maxLines: 1, softWrap: false),
        );
      },
    );
  }
}

/// Rebuilds whenever the pointer enters or leaves.
/// Optimized: uses a ValueNotifier to avoid rebuilding parent widgets.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({
    super.key,
    required this.builder,
    this.cursor = SystemMouseCursors.click,
  });

  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  final ValueNotifier<bool> _hovered = ValueNotifier(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      child: ValueListenableBuilder<bool>(
        valueListenable: _hovered,
        builder: (context, hovered, _) => widget.builder(context, hovered),
      ),
    );
  }
}

/// Lightweight hover detector that doesn't rebuild - use with a static
/// Container or conditional mount so hover changes apply instantly.
class HoverDetector extends StatelessWidget {
  const HoverDetector({
    super.key,
    required this.child,
    this.onHover,
    this.cursor = SystemMouseCursors.click,
  });

  final Widget child;
  final ValueChanged<bool>? onHover;
  final MouseCursor cursor;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: cursor,
      onEnter: (_) => onHover?.call(true),
      onExit: (_) => onHover?.call(false),
      child: child,
    );
  }
}

class PhoenixIconButton extends StatelessWidget {
  const PhoenixIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 40,
    this.iconSize = 20,
    this.active = false,
    this.activeColor,
    this.color,
    this.background,
    this.badge,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double iconSize;
  final bool active;
  final Color? activeColor;
  final Color? color;
  final Color? background;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final accent = activeColor ?? phoenix.brandContent;
    final foreground = active ? accent : (color ?? phoenix.contentMain);
    final button = HoverBuilder(
      cursor: onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      builder: (context, hovered) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.13)
              : hovered
              ? (background ?? phoenix.contentMain.withValues(alpha: 0.07))
              : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(icon, size: iconSize, color: foreground),
            if (badge != null)
              Positioned(top: size * 0.12, right: size * 0.1, child: badge!),
          ],
        ),
      ),
    );

    final tappable = Material(
      color: Colors.transparent,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: button,
      ),
    );

    if (tooltip == null) return tappable;
    return Tooltip(message: tooltip!, child: tappable);
  }
}

enum PhoenixButtonStyle { filled, tonal, outline, ghost }

class PhoenixButton extends StatelessWidget {
  const PhoenixButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.style = PhoenixButtonStyle.filled,
    this.height = 42,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
    this.expand = false,
    this.fontSize = 13.5,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final PhoenixButtonStyle style;
  final double height;
  final EdgeInsets padding;
  final bool expand;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    late Color foreground;
    Border? border;

    switch (style) {
      case PhoenixButtonStyle.filled:
        foreground = phoenix.isDark ? phoenix.bgMain : Colors.white;
      case PhoenixButtonStyle.tonal:
        foreground = phoenix.brandContent;
      case PhoenixButtonStyle.outline:
        foreground = phoenix.contentMain;
        border = Border.all(color: phoenix.contentMain.withValues(alpha: 0.18));
      case PhoenixButtonStyle.ghost:
        foreground = phoenix.contentSoft;
    }

    final child = HoverBuilder(
      cursor: onPressed == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      builder: (context, hovered) {
        final fill = switch (style) {
          PhoenixButtonStyle.filled =>
            hovered
                ? Color.lerp(phoenix.brandMain, Colors.white, 0.12)!
                : phoenix.brandMain,
          PhoenixButtonStyle.tonal => phoenix.brandContent.withValues(
            alpha: hovered ? 0.2 : 0.13,
          ),
          PhoenixButtonStyle.outline =>
            hovered
                ? phoenix.contentMain.withValues(alpha: 0.06)
                : Colors.transparent,
          PhoenixButtonStyle.ghost =>
            hovered
                ? phoenix.contentMain.withValues(alpha: 0.06)
                : Colors.transparent,
        };
        return Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(100),
            border: border,
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: fontSize + 5, color: foreground),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        );
      },
    );

    return SizedBox(
      width: expand ? double.infinity : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(100),
          onTap: onPressed,
          child: child,
        ),
      ),
    );
  }
}

/// A custom seek bar that matches Phoenix's hairline progress track.
class PhoenixSeekBar extends StatefulWidget {
  const PhoenixSeekBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.height = 22,
    this.thickness = 3,
    this.activeColor,
    this.trackColor,
    this.alwaysShowThumb = false,
    this.thumbRadius = 6,
    this.expandHitArea = true,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double height;
  final double thickness;
  final Color? activeColor;
  final Color? trackColor;
  final bool alwaysShowThumb;
  final double thumbRadius;
  final bool expandHitArea;

  @override
  State<PhoenixSeekBar> createState() => _PhoenixSeekBarState();
}

class _PhoenixSeekBarState extends State<PhoenixSeekBar> {
  bool _hovering = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final active = widget.activeColor ?? phoenix.brandContent;
    final track =
        widget.trackColor ?? phoenix.contentMain.withValues(alpha: 0.16);
    final showThumb = widget.alwaysShowThumb || _hovering || _dragging;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          void update(Offset local) {
            final next = (local.dx / width).clamp(0.0, 1.0);
            widget.onChanged(next);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => update(details.localPosition),
            onHorizontalDragStart: (details) {
              setState(() => _dragging = true);
              update(details.localPosition);
            },
            onHorizontalDragUpdate: (details) => update(details.localPosition),
            onHorizontalDragEnd: (_) {
              setState(() => _dragging = false);
              widget.onChangeEnd?.call(widget.value);
            },
            onHorizontalDragCancel: () => setState(() => _dragging = false),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _SeekPainter(
                  value: widget.value.clamp(0.0, 1.0),
                  active: active,
                  track: track,
                  thickness: widget.thickness,
                  thumb: showThumb ? active : null,
                  thumbRadius: widget.thumbRadius,
                  hoverProgress: _hovering && !_dragging,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SeekPainter extends CustomPainter {
  const _SeekPainter({
    required this.value,
    required this.active,
    required this.track,
    required this.thickness,
    required this.thumb,
    required this.thumbRadius,
    required this.hoverProgress,
  });

  final double value;
  final Color active;
  final Color track;
  final double thickness;
  final Color? thumb;
  final double thumbRadius;
  final bool hoverProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final radius = Radius.circular(thickness);
    final trackPaint = Paint()..color = track;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, centerY - thickness / 2, size.width, thickness),
        radius,
      ),
      trackPaint,
    );

    final filled = size.width * value;
    if (filled > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, centerY - thickness / 2, filled, thickness),
          radius,
        ),
        Paint()
          ..shader =
              LinearGradient(colors: [active.withValues(alpha: 0.75), active])
                  .createShader(
                    Rect.fromLTWH(0, centerY, math.max(filled, 1), thickness),
                  ),
      );
    }

    if (thumb != null) {
      canvas.drawCircle(
        Offset(filled, centerY),
        thumbRadius + 3,
        Paint()..color = thumb!.withValues(alpha: 0.18),
      );
      canvas.drawCircle(
        Offset(filled, centerY),
        thumbRadius,
        Paint()..color = thumb!,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SeekPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.active != active ||
      oldDelegate.thumb != thumb ||
      oldDelegate.track != track ||
      oldDelegate.thickness != thickness ||
      oldDelegate.thumbRadius != thumbRadius;
}

/// Static "now playing" indicator. Previously every instance ran its own
/// repeating 60 fps AnimationController (14+ at once across rows/screens);
/// the bars are now drawn statically, which reads the same at tile size
/// with zero ticker cost.
class EqBars extends StatelessWidget {
  const EqBars({
    super.key,
    this.playing = true,
    this.color,
    this.size = 18,
    this.barCount = 4,
    this.strokeWidth = 2.6,
  });

  final bool playing;
  final Color? color;
  final double size;
  final int barCount;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _EqPainter(
          color: color ?? context.phoenix.brandContent,
          bars: playing
              ? const [0.85, 0.5, 0.95, 0.65]
              : const [0.5, 0.32, 0.62, 0.42],
          strokeWidth: strokeWidth,
          barCount: barCount,
        ),
      ),
    );
  }
}

class _EqPainter extends CustomPainter {
  const _EqPainter({
    required this.color,
    required this.strokeWidth,
    this.barCount = 4,
    this.bars = const [],
  });

  final Color color;
  final double strokeWidth;
  final int barCount;
  final List<double> bars;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final gap = barCount > 1
        ? (size.width - barCount * strokeWidth) / (barCount - 1)
        : 0.0;
    for (var i = 0; i < barCount; i++) {
      final value = bars.isNotEmpty ? bars[i % bars.length] : 0.5;
      final barHeight = size.height * value;
      final x = strokeWidth / 2 + i * (strokeWidth + gap);
      canvas.drawLine(
        Offset(x, (size.height - barHeight) / 2 + barHeight),
        Offset(x, (size.height - barHeight) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EqPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.barCount != barCount ||
      !listEquals(oldDelegate.bars, bars);
}

/// A larger decorative waveform for hero cards and the full player.
class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    this.color,
    this.progress,
    this.barCount = 64,
    this.seed = 7,
    this.animate = false,
    this.height = 56,
  });

  final Color? color;
  final double? progress;
  final int barCount;
  final int seed;
  final bool animate;
  final double height;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final active = color ?? phoenix.brandContent;
    final painter = _WavePainter(
      active: active,
      inactive: phoenix.contentMain.withValues(alpha: 0.16),
      progress: progress,
      barCount: barCount,
      seed: seed,
    );
    // Intentionally static even when [animate] is set: a repeating ticker
    // behind the progress bar cost a full repaint every frame.
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: painter),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.active,
    required this.inactive,
    required this.barCount,
    required this.seed,
    this.progress,
    this.phase = 0,
  });

  final Color active;
  final Color inactive;
  final int barCount;
  final int seed;
  final double? progress;
  final double phase;

  _WavePainter withPhase(double value) => _WavePainter(
    active: active,
    inactive: inactive,
    barCount: barCount,
    seed: seed,
    progress: progress,
    phase: value,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final gap = size.width / barCount;
    final barWidth = math.max(2.0, gap * 0.45);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    for (var i = 0; i < barCount; i++) {
      final base =
          0.16 +
          rnd.nextDouble() * 0.55 +
          0.24 * math.sin(phase * math.pi * 2 + i * 0.35);
      final normalized = base.clamp(0.1, 1.0);
      final barHeight = size.height * normalized;
      final x = gap * i + gap / 2;
      final played = progress == null || (i / barCount) <= progress!;
      paint.color = played ? active.withValues(alpha: 0.75) : inactive;
      canvas.drawLine(
        Offset(x, (size.height - barHeight) / 2),
        Offset(x, (size.height + barHeight) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.progress != progress ||
      oldDelegate.active != active ||
      oldDelegate.inactive != inactive;
}

/// Sort dropdown used by Music/Playlists sections. [value] is the
/// currently selected label; selection reports the option index.
class SortButton extends StatelessWidget {
  const SortButton({
    super.key,
    required this.value,
    required this.options,
    required this.onSelected,
  });

  final String value;
  final List<String> options;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return PopupMenuButton<int>(
      tooltip: 'Sort by',
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      color: phoenix.isDark ? phoenix.bgOverlayTop : phoenix.bgOverlay,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (context) => [
        for (var i = 0; i < options.length; i++)
          PopupMenuItem<int>(
            value: i,
            height: 42,
            child: Row(
              children: [
                Icon(
                  i == options.indexOf(value)
                      ? Icons.check_rounded
                      : Icons.sort_rounded,
                  size: 17,
                  color: i == options.indexOf(value)
                      ? phoenix.brandContent
                      : phoenix.contentSoft,
                ),
                const SizedBox(width: 10),
                Text(
                  'Sort by ${options[i].toLowerCase()}',
                  style: TextStyle(fontSize: 12.5, color: phoenix.contentMain),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: phoenix.contentMain.withValues(alpha: 0.09),
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.sort_rounded, size: 16, color: phoenix.contentSoft),
            const SizedBox(width: 7),
            Text(
              value,
              style: TextStyle(fontSize: 11.5, color: phoenix.contentSoft),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: phoenix.contentWeak,
            ),
          ],
        ),
      ),
    );
  }
}

/// A [Scrollbar] that owns its [ScrollController] and hands it to the
/// scroll view built by [child], so the thumb is always paintable and
/// draggable. (An implicit PrimaryScrollController never attaches to
/// Silky scroll views, which left thumbs unpaintable once they became
/// always-visible.)
class ControlledScrollbar extends StatefulWidget {
  const ControlledScrollbar({super.key, required this.child, this.thickness});

  final Widget Function(ScrollController controller) child;
  final double? thickness;

  @override
  State<ControlledScrollbar> createState() => _ControlledScrollbarState();
}

class _ControlledScrollbarState extends State<ControlledScrollbar> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      thickness: widget.thickness,
      child: widget.child(_controller),
    );
  }
}

/// Circular play/pause transport button with polished pointer
/// feedback: pointer cursor, gentle grow + brand glow on hover, and a
/// press-down dip. Used by the mini, compact and full transport bars.
class PlayPauseButton extends StatefulWidget {
  const PlayPauseButton({
    super.key,
    required this.isPlaying,
    required this.onPressed,
    this.size = 40,
    this.iconSize,
  });

  final bool isPlaying;
  final VoidCallback? onPressed;
  final double size;
  final double? iconSize;

  @override
  State<PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<PlayPauseButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final enabled = widget.onPressed != null;
    final scale = !enabled
        ? 1.0
        : _pressed
        ? 0.94
        : _hovered
        ? 1.07
        : 1.0;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: AnimatedScale(
              scale: scale,
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              // NOTE: no width/height on the AnimatedContainer — it
              // animates constraints from null on first build, which
              // transiently changes layout size (overflow in tight
              // columns). The SizedBox above fixes the layout size;
              // only the decoration (glow shadow) animates here.
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [phoenix.brandContent, phoenix.brandMain],
                  ),
                  boxShadow: _hovered && enabled
                      ? [
                          BoxShadow(
                            color: phoenix.brandContent.withValues(alpha: 0.45),
                            blurRadius: 14,
                          ),
                        ]
                      : const [],
                ),
                child: Icon(
                  widget.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: widget.iconSize ?? widget.size * 0.55,
                  color: phoenix.isDark ? phoenix.bgMain : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.trailing,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Optional control rendered at the right, before [actionLabel]
  /// (used for the playlist-grid sort button).
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.texts.headlineSmall?.copyWith(
                    fontSize: 19,
                    letterSpacing: -0.2,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: context.texts.bodySmall?.copyWith(
                      color: phoenix.contentSoft,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[trailing!, const SizedBox(width: 6)],
          if (actionLabel != null)
            HoverBuilder(
              builder: (context, hovered) => InkWell(
                splashFactory: NoSplash.splashFactory,
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    actionLabel!,
                    style: context.texts.labelLarge?.copyWith(
                      color: hovered
                          ? phoenix.contentMain
                          : phoenix.contentSoft,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PhoenixChip extends StatelessWidget {
  const PhoenixChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.small = false,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      cursor: onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      builder: (context, hovered) {
        final selectedColor = phoenix.brandContent;
        return InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: onTap,
          borderRadius: BorderRadius.circular(100),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: small ? 12 : 15,
              vertical: small ? 7 : 9,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(100),
              color: selected
                  ? selectedColor.withValues(alpha: 0.14)
                  : hovered
                  ? phoenix.contentMain.withValues(alpha: 0.09)
                  : phoenix.bgOverlay.withValues(alpha: 0.7),
              border: Border.all(
                color: selected
                    ? selectedColor.withValues(alpha: 0.4)
                    : phoenix.contentMain.withValues(
                        alpha: hovered ? 0.12 : 0.06,
                      ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 14,
                    color: selected ? selectedColor : phoenix.contentSoft,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: small ? 11.5 : 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? selectedColor : phoenix.contentSoft,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Page heading used across the library screens.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.eyebrow,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final String? eyebrow;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null) ...[
                Text(
                  eyebrow!.toUpperCase(),
                  style: context.texts.labelSmall?.copyWith(
                    color: phoenix.brandContent,
                    letterSpacing: 1.6,
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                title,
                style: context.texts.headlineLarge?.copyWith(fontSize: 30),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  style: context.texts.bodyLarge?.copyWith(
                    color: phoenix.contentSoft,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 16),
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          actions[i],
        ],
      ],
    );
  }
}

void showPhoenixSnack(BuildContext context, String message, {IconData? icon}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 2),
      width: 340,
      content: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: context.phoenix.brandContent),
            const SizedBox(width: 10),
          ],
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );
}
