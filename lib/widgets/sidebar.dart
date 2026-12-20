import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import 'common.dart';
import 'phoenix_logo.dart';

class PhoenixSidebar extends StatelessWidget {
  const PhoenixSidebar({
    super.key,
    required this.controller,
    required this.rail,
    required this.onEqualizer,
    required this.onSleepTimer,
  });

  final PhoenixController controller;
  final bool rail;
  final VoidCallback onEqualizer;
  final VoidCallback onSleepTimer;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final width = rail ? 78.0 : 244.0;

    return Container(
      width: width,
      decoration: BoxDecoration(
        // Deep accent shade in dark mode (follows the theme color);
        // plain bgMain in light mode. See PhoenixPalette.chromeBg.
        color: phoenix.chromeBg,
        border: Border(right: BorderSide(color: phoenix.hairline)),
      ),
      child: SafeArea(
        // Two layout modes, switched on the available height:
        //  * tall enough (>= 640 full / >= 430 rail): a fixed-height
        //    Column whose Spacer pins
        //    the bottom items — no scroll view and, importantly, no
        //    IntrinsicHeight wrapper (intrinsic measurement of the whole
        //    sidebar runs on EVERY layout, a major cost while the window
        //    is being resized).
        //  * short: a natural-height scrollable Column (no Spacer/flex,
        //    which are illegal in unbounded scroll heights).
        // 640px is above the sidebar's natural content height (~600 in
        // full mode, less in rail), so the tall mode never overflows at
        // the default text scale.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.maxHeight;
            // Rail content is much shorter (~400px, no promo card/labels),
            // so it can pin its bottom items at ordinary window heights.
            final tall = available >= (rail ? 430 : 640);
            final column = Column(
              crossAxisAlignment: rail
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.stretch,
              mainAxisSize: tall ? MainAxisSize.max : MainAxisSize.min,
              children: [
                const SizedBox(height: 16),
                _Brand(rail: rail),
                const SizedBox(height: 20),
                if (!rail)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 26),
                    child: Text(
                      'BROWSE',
                      style: context.texts.labelSmall?.copyWith(
                        color: phoenix.contentWeak,
                        letterSpacing: 1.8,
                        fontSize: 9.5,
                      ),
                    ),
                  ),
                if (!rail)
                  const SizedBox(height: 10)
                else
                  const SizedBox(height: 4),
                _NavButton(
                  icon: Icons.home_rounded,
                  label: 'Home',
                  index: 0,
                  controller: controller,
                  rail: rail,
                ),
                _NavButton(
                  icon: Icons.library_music_rounded,
                  label: 'Music',
                  index: 1,
                  controller: controller,
                  rail: rail,
                ),
                _NavButton(
                  icon: Icons.queue_music_rounded,
                  label: 'Playlists',
                  index: 2,
                  controller: controller,
                  rail: rail,
                ),
                if (!rail)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(26, 22, 26, 10),
                    child: Text(
                      'TOOLS',
                      style: context.texts.labelSmall?.copyWith(
                        color: phoenix.contentWeak,
                        letterSpacing: 1.8,
                        fontSize: 9.5,
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 14),
                _ActionButton(
                  icon: Icons.graphic_eq_rounded,
                  label: 'Equalizer',
                  rail: rail,
                  onTap: onEqualizer,
                ),
                _ActionButton(
                  icon: Icons.bedtime_rounded,
                  label: 'Sleep timer',
                  rail: rail,
                  onTap: onSleepTimer,
                  trailing: controller.sleepActive
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: phoenix.brandContent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            controller.sleepLabel ?? 'On',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: phoenix.brandContent,
                            ),
                          ),
                        )
                      : null,
                ),
                if (tall) const Spacer(),
                if (controller.sleepActive && rail)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Tooltip(
                      message: 'Sleep timer آ· ${controller.sleepLabel}',
                      child: PhoenixIconButton(
                        icon: Icons.bedtime_rounded,
                        active: true,
                        onTap: onSleepTimer,
                      ),
                    ),
                  ),
                if (!rail) _CustomBackgroundCard(controller: controller),
                if (!rail) const SizedBox(height: 10),
                _ActionButton(
                  icon: Icons.settings_rounded,
                  label: 'Settings',
                  rail: rail,
                  onTap: () => controller.goTo(3),
                  selected: controller.navIndex == 3,
                ),
                const SizedBox(height: 10),
                if (!rail)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      'Phoenix Player · $kAppVersion',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9.5,
                        letterSpacing: 0.2,
                        color: phoenix.contentWeak.withValues(alpha: 0.65),
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 12),
              ],
            );
            if (tall) {
              return SizedBox(height: available, child: column);
            }
            return ControlledScrollbar(
              thickness: 4,
              child: (scrollController) => SilkySingleChildScrollView(
                controller: scrollController,
                silkyScrollDuration: silkyScrollConfig.silkyScrollDuration,
                animationCurve: silkyScrollConfig.animationCurve,
                enableStretchEffect: false,
                physics: const ClampingScrollPhysics(),
                child: column,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.rail});
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => Padding(
        padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhoenixBird(size: rail ? 32 : 34),
            if (!rail) ...[
              const SizedBox(width: 10),
              PhoenixWordmark(height: 19, color: phoenix.contentMain),
            ],
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.index,
    required this.controller,
    required this.rail,
  });

  final IconData icon;
  final String label;
  final int index;
  final PhoenixController controller;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final selected = controller.navIndex == index;
    return _SidebarItem(
      icon: icon,
      label: label,
      selected: selected,
      rail: rail,
      onTap: () {
        controller.closePlayer();
        controller.closeSearch();
        controller.goTo(index);
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.rail,
    this.selected = false,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool rail;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return _SidebarItem(
      icon: icon,
      label: label,
      selected: selected,
      rail: rail,
      onTap: onTap,
      trailing: trailing,
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.rail,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool rail;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;

    // In rail mode, don't create label/trailing widgets at all to avoid layout issues
    final labelWidget = !rail
        ? Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? phoenix.contentMain : phoenix.contentSoft,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          )
        : const SizedBox.shrink();

    final trailingWidget = (!rail && trailing != null)
        ? trailing!
        : const SizedBox.shrink();

    final content = HoverBuilder(
      builder: (context, hovered) => Container(
        height: 44,
        margin: EdgeInsets.symmetric(horizontal: rail ? 12 : 14, vertical: 2),
        padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: selected
              ? LinearGradient(
                  colors: [
                    phoenix.brandContent.withValues(alpha: 0.16),
                    phoenix.brandContent.withValues(alpha: 0.06),
                  ],
                )
              : null,
          color: !selected && hovered
              ? phoenix.contentMain.withValues(alpha: 0.05)
              : null,
        ),
        child: Row(
          mainAxisAlignment: rail
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            Container(
              width: 3,
              height: selected ? 18 : 0,
              margin: EdgeInsets.only(right: rail ? 0 : 11),
              decoration: BoxDecoration(
                color: phoenix.brandContent,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Icon(
              icon,
              size: 20,
              color: selected ? phoenix.brandContent : phoenix.contentSoft,
            ),
            if (!rail) ...[
              const SizedBox(width: 12),
              labelWidget,
              trailingWidget,
            ],
          ],
        ),
      ),
    );

    final tappable = Material(
      color: Colors.transparent,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: content,
      ),
    );

    return rail ? Tooltip(message: label, child: tappable) : tappable;
  }
}

/// Shortcut card into the real player-background settings (Settings â†’
/// Player background). The previous fake dialog living here had an
/// unimplemented Apply button; it was removed in favor of the working
/// settings section.
class _CustomBackgroundCard extends StatelessWidget {
  const _CustomBackgroundCard({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(18),
          onTap: () => controller.goTo(3),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: phoenix.isDark
                    ? [
                        phoenix.brandBg,
                        phoenix.bgOverlayTop.withValues(alpha: 0.85),
                      ]
                    : [phoenix.brandBg, phoenix.bgOverlayTop],
              ),
              border: Border.all(
                color: phoenix.brandContent.withValues(alpha: 0.12),
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -18,
                  bottom: -20,
                  child: Opacity(
                    opacity: 0.12,
                    child: Transform.rotate(
                      angle: -0.18,
                      child: const PhoenixBird(size: 102),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.wallpaper_rounded,
                            size: 15,
                            color: phoenix.brandContent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Custom Background',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: kDisplayFont,
                                fontSize: 15,
                                letterSpacing: 0.4,
                                color: phoenix.contentMain,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Set custom background for player',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: phoenix.contentSoft,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 11),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: phoenix.contentMain.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Customize',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: phoenix.contentMain,
                          ),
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
