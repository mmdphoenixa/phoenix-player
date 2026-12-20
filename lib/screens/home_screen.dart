import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import '../widgets/artwork.dart';
import '../widgets/common.dart';
import '../widgets/song_tile.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.onEqualizer,
    required this.onSleepTimer,
    this.active = true,
  });

  final PhoenixController controller;
  final VoidCallback onEqualizer;
  final VoidCallback onSleepTimer;

  /// False when this page is mounted offscreen in the shell's
  /// IndexedStack: skip building content entirely (state and scroll
  /// position are preserved by the framework/PageStorage).
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (!active) return const SizedBox.shrink();
    final phoenix = context.phoenix;
    final now = DateTime.now();
    final greeting = now.hour < 12
        ? 'Good morning'
        : now.hour < 18
        ? 'Good afternoon'
        : 'Good evening';

    return ControlledScrollbar(
      child: (scrollController) => SilkySingleChildScrollView(
        controller: scrollController,
        silkyConfig: silkyScrollConfig,
        key: const PageStorageKey('home-scroll'),
        padding: const EdgeInsets.fromLTRB(34, 28, 34, 36),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PageHeader(
                  eyebrow: _dateLine(now),
                  title: greeting,
                  subtitle:
                      'A quiet room, a good record, and nowhere else to be.',
                  actions: [
                    _SearchTrigger(onTap: controller.openSearch),
                    PhoenixIconButton(
                      icon: controller.themeMode == ThemeMode.dark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      tooltip: controller.themeMode == ThemeMode.dark
                          ? 'Switch to light mode'
                          : 'Switch to dark mode',
                      onTap: controller.toggleThemeMode,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                if (controller.allSongs.isEmpty)
                  _EmptyHero(controller: controller)
                else ...[
                  _HeroBanner(controller: controller),
                  const SizedBox(height: 30),
                  SectionHeader(
                    title: 'Recently played',
                    subtitle: 'Jump back into the records you had on repeat.',
                    actionLabel: 'See all',
                    onAction: () => controller.goTo(1),
                  ),
                  const SizedBox(height: 14),
                  _AlbumShelf(controller: controller),
                  const SizedBox(height: 30),
                  SectionHeader(
                    title: 'Your mixes',
                    subtitle:
                        'Smart playlists that keep themselves up to date.',
                    actionLabel: 'Playlists',
                    onAction: () => controller.goTo(2),
                  ),
                  const SizedBox(height: 14),
                  _MixGrid(controller: controller),
                  const SizedBox(height: 30),
                  SectionHeader(
                    title: 'Recently added',
                    subtitle: 'Fresh in your local library.',
                    actionLabel: 'See all',
                    onAction: () => controller.goTo(1),
                  ),
                  const SizedBox(height: 8),
                  const SongListHeader(),
                  RepaintBoundary(
                    child: ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: controller.recentlyAdded.length,
                      itemBuilder: (context, i) => SongRow(
                        song: controller.recentlyAdded[i],
                        controller: controller,
                        queue: controller.recentlyAdded,
                        index: i,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Row(
                  children: [
                    Icon(
                      Icons.offline_bolt_rounded,
                      size: 14,
                      color: phoenix.contentWeak,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Your library lives on this device · ${controller.allSongs.length} songs · ${controller.allAlbums.length} albums',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: phoenix.contentWeak,
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: ButtonStyle(splashFactory: NoSplash.splashFactory),
                      onPressed: onSleepTimer,
                      icon: Icon(
                        Icons.bedtime_rounded,
                        size: 14,
                        color: phoenix.contentSoft,
                      ),
                      label: Text(
                        controller.sleepActive
                            ? 'Sleep · ${controller.sleepLabel}'
                            : 'Sleep timer',
                        style: TextStyle(
                          fontSize: 11,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      style: ButtonStyle(splashFactory: NoSplash.splashFactory),
                      onPressed: onEqualizer,
                      icon: Icon(
                        Icons.graphic_eq_rounded,
                        size: 14,
                        color: phoenix.contentSoft,
                      ),
                      label: Text(
                        'Equalizer',
                        style: TextStyle(
                          fontSize: 11,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _dateLine(DateTime now) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${weekdays[now.weekday - 1]} · ${months[now.month - 1]} ${now.day}, ${now.year}';
  }
}

class _SearchTrigger extends StatelessWidget {
  const _SearchTrigger({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(100),
          onTap: onTap,
          child: Container(
            width: 264,
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: phoenix.bgOverlay.withValues(alpha: hovered ? 0.9 : 0.65),
              borderRadius: BorderRadius.circular(100),
              border: Border.all(
                color: phoenix.contentMain.withValues(
                  alpha: hovered ? 0.14 : 0.07,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: phoenix.contentSoft,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Search songs, albums…',
                    style: TextStyle(fontSize: 12, color: phoenix.contentWeak),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: phoenix.contentMain.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Ctrl F',
                    style: TextStyle(
                      fontSize: 9,
                      color: phoenix.contentWeak,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hero shown while the library has no tracks: explains the first step
/// (adding a music folder) instead of showing an empty Daily Mix.
class _EmptyHero extends StatelessWidget {
  const _EmptyHero({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final hasFolders = controller.musicFolders.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Container(
        height: 256,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: phoenix.isDark
                ? [phoenix.bgOverlayTop, phoenix.brandBg, phoenix.bgOverlay]
                : [phoenix.bgOverlayTop, phoenix.brandBg, phoenix.bgOverlay],
          ),
          border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.1)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(34, 26, 34, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: phoenix.brandContent.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(
                    color: phoenix.brandContent.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.folder_open_rounded,
                      size: 11,
                      color: phoenix.brandContent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'SET UP YOUR LIBRARY',
                      style: TextStyle(
                        fontSize: 9,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                        color: phoenix.brandContent,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                hasFolders ? 'No songs found yet' : 'Your library is empty',
                style: context.texts.displayMedium?.copyWith(
                  fontSize: 40,
                  color: phoenix.contentMain,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hasFolders
                    ? 'No supported audio files were found in your folders. '
                          'Supported: MP3, FLAC, WAV, OGG, M4A, AAC, Opus.'
                    : 'Add the folder your music lives in and Phoenix Player will '
                          'index it — your songs stay right here on this PC.',
                style: TextStyle(fontSize: 13, color: phoenix.contentSoft),
              ),
              const Spacer(),
              PhoenixButton(
                label: hasFolders ? 'Open Settings' : 'Add music folder',
                icon: Icons.folder_open_rounded,
                height: 42,
                onPressed: () => controller.goTo(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final mix = controller.dailyMix;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 820;
        return ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Container(
            height: compact ? 230 : 256,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: phoenix.isDark
                    ? [phoenix.bgOverlayTop, phoenix.brandBg, phoenix.bgOverlay]
                    : [
                        phoenix.bgOverlayTop,
                        phoenix.brandBg,
                        phoenix.bgOverlay,
                      ],
              ),
              border: Border.all(
                color: phoenix.brandContent.withValues(alpha: 0.1),
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -100,
                  top: -140,
                  child: Container(
                    width: 420,
                    height: 420,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          phoenix.brandContent.withValues(alpha: 0.20),
                          phoenix.brandContent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 220,
                  bottom: -170,
                  child: Container(
                    width: 360,
                    height: 360,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          phoenix.brandMain.withValues(alpha: 0.13),
                          phoenix.brandMain.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _HeroPatternPainter(
                        color: phoenix.contentMain.withValues(alpha: 0.05),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 26 : 34,
                    24,
                    compact ? 20 : 26,
                    22,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: phoenix.contentMain.withValues(
                                  alpha: 0.09,
                                ),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(
                                  color: phoenix.contentMain.withValues(
                                    alpha: 0.08,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 11,
                                    color: phoenix.brandContent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'MADE FOR YOU',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.4,
                                      color: phoenix.brandContent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Text(
                              mix.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.texts.displayMedium?.copyWith(
                                fontSize: compact ? 38 : 46,
                                color: phoenix.contentMain,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              mix.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                color: phoenix.contentSoft,
                              ),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                PhoenixButton(
                                  label: 'Play mix',
                                  icon: Icons.play_arrow_rounded,
                                  height: 40,
                                  onPressed: () => controller.playPlaylist(mix),
                                ),
                                const SizedBox(width: 10),
                                PhoenixButton(
                                  label: 'Shuffle',
                                  icon: Icons.shuffle_rounded,
                                  height: 40,
                                  style: PhoenixButtonStyle.outline,
                                  onPressed: () => controller.playPlaylist(
                                    mix,
                                    shuffled: true,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Flexible(
                                  child: Text(
                                    '${mix.songs.length} songs · ${formatLongDuration(mix.totalDuration)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: phoenix.contentWeak,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (!compact)
                        Expanded(
                          flex: 5,
                          child: _HeroCovers(controller: controller),
                        )
                      else
                        const SizedBox(width: 16),
                    ],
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

class _HeroCovers extends StatelessWidget {
  const _HeroCovers({required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final songs = controller.dailyMix.songs;
    if (songs.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: SizedBox.expand(
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (songs.length > 4)
              Positioned(
                right: 112,
                top: 36,
                child: Transform.rotate(
                  angle: -0.16,
                  child: _HeroCover(
                    spec: songs[4].art,
                    size: 118,
                    radius: 16,
                    shadow: 18,
                    opacity: 0.75,
                  ),
                ),
              ),
            if (songs.length > 2)
              Positioned(
                right: 34,
                bottom: 24,
                child: Transform.rotate(
                  angle: 0.12,
                  child: _HeroCover(
                    spec: songs[2].art,
                    size: 96,
                    radius: 14,
                    shadow: 16,
                    opacity: 0.62,
                  ),
                ),
              ),
            Positioned(
              right: 74,
              top: 18,
              child: Transform.rotate(
                angle: 0.045,
                child: _HeroCover(
                  spec: songs[0].art,
                  size: 178,
                  radius: 22,
                  shadow: 34,
                  opacity: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroCover extends StatelessWidget {
  const _HeroCover({
    required this.spec,
    required this.size,
    required this.radius,
    required this.shadow,
    required this.opacity,
  });

  final ArtSpec spec;
  final double size;
  final double radius;
  final double shadow;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius)),
        child: Artwork(spec: spec, borderRadius: BorderRadius.circular(radius)),
      ),
    );
  }
}

class _HeroPatternPainter extends CustomPainter {
  const _HeroPatternPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    for (var i = 1; i <= 4; i++) {
      final radius = size.shortestSide * (0.25 + i * 0.18);
      canvas.drawCircle(
        Offset(size.width * 0.74, size.height * 0.44),
        radius,
        paint,
      );
    }
    final dot = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 26) {
      canvas.drawCircle(Offset(x, size.height - 10), 1.1, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _HeroPatternPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _AlbumShelf extends StatelessWidget {
  const _AlbumShelf({required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final albums = controller.recentlyPlayedAlbums;
    if (albums.isEmpty) {
      return Container(
        height: 180,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.phoenix.bgOverlay.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          'Play something and it will show up here.',
          style: context.texts.bodyMedium,
        ),
      );
    }
    return SizedBox(
      height: 220,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: albums.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, index) => AlbumTile(
          album: albums[index],
          controller: controller,
          size: 164,
          // Tapping plays the recently played song this tile is anchored
          // on (with its album as queue) instead of opening an album.
          onTap: () {
            final album = albums[index];
            final anchor = controller.recentlyPlayed.firstWhere(
              (s) => s.album == album.title && s.artist == album.artist,
              orElse: () => album.songs.first,
            );
            controller.playSong(anchor, queue: album.songs);
          },
        ),
      ),
    );
  }
}

class _MixGrid extends StatelessWidget {
  const _MixGrid({required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final mixes = controller.smartPlaylists;
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 820;
        if (narrow) {
          return Column(
            children: [
              for (var i = 0; i < mixes.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _MixCard(playlist: mixes[i], controller: controller),
              ],
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < mixes.length; i++) ...[
              if (i > 0) const SizedBox(width: 14),
              Expanded(
                child: _MixCard(playlist: mixes[i], controller: controller),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MixCard extends StatelessWidget {
  const _MixCard({required this.playlist, required this.controller});
  final Playlist playlist;
  final PhoenixController controller;

  IconData get _icon => switch (playlist.id) {
    'smart_recent' => Icons.history_rounded,
    'smart_most' => Icons.local_fire_department_rounded,
    'smart_favorites' => Icons.favorite_rounded,
    _ => Icons.queue_music_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final covers = controller.coversFor(playlist);
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          onTap: () => controller.playPlaylist(playlist),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: hovered
                  ? phoenix.surfaceRaised
                  : phoenix.bgOverlay.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: phoenix.contentMain.withValues(
                  alpha: hovered ? 0.1 : 0.05,
                ),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 70,
                  height: 70,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MosaicArtwork(
                        specs: covers,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      if (hovered)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.8, end: 1.0),
                            duration: const Duration(milliseconds: 140),
                            curve: Curves.easeOutCubic,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(_icon, size: 12, color: phoenix.brandContent),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              playlist.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: phoenix.contentMain,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        playlist.meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: phoenix.contentWeak,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        playlist.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: phoenix.contentSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
