import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';

import '../data/library.dart';
import '../services/settings_service.dart';
import '../services/update_service.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import '../widgets/brand_icons.dart';
import '../widgets/common.dart';
import '../widgets/dialogs.dart';
import '../widgets/phoenix_logo.dart';
import '../platform/platform.dart';
import '../services/library_scanner.dart';

/// Manual update check (Settings → About): queries GitHub Releases,
/// offers the newest Setup installer, then hands over to the wizard.
Future<void> _checkForUpdates(
  BuildContext context,
  PhoenixController controller,
) async {
  UpdateInfo? info;
  try {
    info = await UpdateService.checkForUpdate(kAppVersion);
  } catch (_) {
    if (context.mounted) {
      showPhoenixSnack(
        context,
        'Could not check for updates. Check your connection and try again.',
        icon: Icons.cloud_off_rounded,
      );
    }
    return;
  }
  if (!context.mounted) return;
  if (info == null) {
    showPhoenixSnack(
      context,
      'Phoenix Player $kAppVersion is up to date.',
      icon: Icons.check_circle_rounded,
    );
    return;
  }
  final update = info;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Version ${update.version} is available'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Text(
            update.notes.isEmpty ? 'Bug fixes and improvements.' : update.notes,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Later'),
        ),
        PhoenixButton(
          label: 'Download & install',
          icon: Icons.download_rounded,
          height: 38,
          fontSize: 12.5,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<double?>(null);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Downloading update'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (context, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: value),
              const SizedBox(height: 12),
              Text(
                value == null
                    ? 'Downloading Phoenix Player ${update.version}…'
                    : 'Downloading… ${(value * 100).round()}%',
              ),
            ],
          ),
        ),
      ),
    ),
  );
  File file;
  try {
    file = await UpdateService.downloadUpdate(
      update,
      onProgress: (p) => progress.value = p,
    );
  } catch (_) {
    progress.dispose();
    if (context.mounted) {
      Navigator.of(context).pop();
      showPhoenixSnack(
        context,
        'Update download failed. Try again later.',
        icon: Icons.error_outline_rounded,
      );
    }
    return;
  }
  progress.dispose();
  if (context.mounted) Navigator.of(context).pop();
  await UpdateService.startInstaller(file);
  await Future<void>.delayed(const Duration(milliseconds: 700));
  controller.dispose();
  exit(0);
}

/// Display name for a folder path: its last non-empty segment.
String _folderLabel(String path) {
  final parts = path.split(RegExp(r'[\\/]+')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.onEqualizer,
    required this.onSleepTimer,
    this.active = true,
  });

  final PhoenixController controller;
  final VoidCallback onEqualizer;
  final VoidCallback onSleepTimer;

  /// False when mounted offscreen in the shell's IndexedStack: skip
  /// building content entirely (see HomeScreen.active).
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (!active) return const SizedBox.shrink();
    final phoenix = context.phoenix;

    return ControlledScrollbar(
      child: (scrollController) => SilkySingleChildScrollView(
        controller: scrollController,
        silkyConfig: silkyScrollConfig,
        key: const PageStorageKey('settings-scroll'),
        padding: const EdgeInsets.fromLTRB(34, 28, 34, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PageHeader(
                  eyebrow: 'MAKE IT YOURS',
                  title: 'Settings',
                  subtitle: 'Tune the sound, the look and the little details.',
                  actions: [
                    PhoenixTextureButton(
                      icon: controller.themeMode == ThemeMode.dark
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      label: controller.themeMode == ThemeMode.dark
                          ? 'Light'
                          : 'Dark',
                      onTap: controller.toggleThemeMode,
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 860;
                    final left = Column(
                      children: [
                        _SettingsCard(
                          title: 'Appearance',
                          subtitle: 'Phoenix adapts to the room you are in.',
                          children: [
                            _SettingRow(
                              icon: Icons.contrast_rounded,
                              title: 'Theme',
                              subtitle: 'Dark is the classic Phoenix look. Light is gentler in daylight.',
                              trailing: _ThemeSwitch(controller: controller),
                            ),
                            const _RowDivider(),
                            _SettingRow(
                              icon: Icons.palette_rounded,
                              title: 'Accent colour',
                              subtitle: 'Five palettes, all taken from the original app.',
                              stacked: true,
                              trailing: _AccentPicker(controller: controller),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        _PlayerBackgroundCard(controller: controller),
                        const SizedBox(height: 18),
                        _SettingsCard(
                          title: 'Switch player',
                          subtitle: 'How songs move from one to the next.',
                          children: [
                            _SettingRow(
                              icon: Icons.folder_open_rounded,
                              title: 'Scan library on launch',
                              subtitle: controller.isWatchingLibrary
                                  ? 'Watching your music folders for changes.'
                                  : 'Watch your music folders for new files.',
                              trailing: Switch(
                                value: controller.autoScan,
                                onChanged: controller.setAutoScan,
                              ),
                            ),
                            const _RowDivider(),
                            _SettingRow(
                              icon: Icons.waves_rounded,
                              title: 'Gapless playback',
                              subtitle: 'Removes any gaps or pauses that may occur in between tracks.',
                              trailing: Switch(
                                value:
                                    controller.playbackEngine ==
                                    PlaybackEngine.gapless,
                                onChanged: (value) =>
                                    controller.setPlaybackEngine(
                                      value
                                          ? PlaybackEngine.gapless
                                          : PlaybackEngine.legacy,
                                    ),
                              ),
                            ),
                            const _RowDivider(),
                            _SettingRow(
                              icon: Icons.compare_arrows_rounded,
                              title: 'Crossfade',
                              subtitle:
                                  'Set the fade and overlap between tracks.',
                              trailing: Switch(
                                value:
                                    controller.playbackEngine ==
                                    PlaybackEngine.crossfade,
                                onChanged: (value) =>
                                    controller.setPlaybackEngine(
                                      value
                                          ? PlaybackEngine.crossfade
                                          : PlaybackEngine.legacy,
                                    ),
                              ),
                            ),
                            if (controller.playbackEngine ==
                                PlaybackEngine.crossfade) ...[
                              const _RowDivider(),
                              _SettingRow(
                                icon: Icons.timer_outlined,
                                title: 'Crossfade duration',
                                subtitle:
                                    '${controller.crossfadeSeconds.round()} seconds '
                                    'of overlap between tracks.',
                                stacked: true,
                                trailing: Row(
                                  children: [
                                    SizedBox(
                                      width: 34,
                                      child: Text(
                                        '${controller.crossfadeSeconds.round()}s',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: phoenix.contentSoft,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Slider(
                                        value: controller.crossfadeSeconds
                                            .clamp(1, 12),
                                        min: 1,
                                        max: 12,
                                        divisions: 11,
                                        onChanged:
                                            controller.setCrossfadeSeconds,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const _RowDivider(),
                            _SettingRow(
                              icon: Icons.volume_up_rounded,
                              title: 'Normalise volume',
                              subtitle: 'Even out loudness between albums.',
                              trailing: Switch(
                                value: controller.normalizeVolume,
                                onChanged: controller.setNormalize,
                              ),
                            ),
                            const _RowDivider(),
                            _SettingRow(
                              icon: Icons.speed_rounded,
                              title: 'Performance mode',
                              subtitle:
                                  'Simplify full-player effects on slower PCs.',
                              trailing: Switch(
                                value: controller.performanceMode,
                                onChanged: controller.setPerformanceMode,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );

                    final right = Column(
                      children: [
                        _SettingsCard(
                          title: 'Audio',
                          subtitle:
                              'Shape the sound without leaving the player.',
                          children: [
                            _EqualizerSummary(
                              controller: controller,
                              onTap: onEqualizer,
                            ),
                            const _RowDivider(),
                            _SettingRow(
                              icon: Icons.bedtime_rounded,
                              title: 'Sleep timer',
                              subtitle: controller.sleepActive
                                  ? (controller.sleepLabel == 'End of track'
                                        ? 'Active · stops at end of track'
                                        : 'Active · stops in ${controller.sleepLabel ?? 'a moment'}')
                                  : 'Pause playback after a while (with a fade-out), or at the end of the current track.',
                              trailing: PhoenixButton(
                                label: controller.sleepActive
                                    ? 'Edit'
                                    : 'Set timer',
                                height: 34,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                fontSize: 11.5,
                                style: PhoenixButtonStyle.tonal,
                                onPressed: onSleepTimer,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        _SettingsCard(
                          title: 'Library',
                          subtitle: 'Where your music lives on this PC.',
                          children: [
                            if (controller.musicFolders.isNotEmpty)
                              for (final folder in controller.musicFolders)
                                _LibraryFolder(
                                  label: _folderLabel(folder),
                                  path: folder,
                                  icon: Icons.folder_rounded,
                                  count: controller
                                      .localSongsInFolder(folder)
                                      .length,
                                  onRemove: () async {
                                    await controller.removeMusicFolder(folder);
                                    if (!context.mounted) return;
                                    showPhoenixSnack(
                                      context,
                                      'Removed folder: $folder',
                                      icon: Icons.folder_off_rounded,
                                    );
                                  },
                                )
                            else
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  4,
                                  10,
                                  10,
                                ),
                                child: Text(
                                  'No music folder yet — add one below and '
                                  'Phoenix Player will index every supported audio file in it.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: phoenix.contentSoft,
                                  ),
                                ),
                              ),
                            _LibraryFolderAddButton(
                              onAdd: () async {
                                final path =
                                    await LibraryScanner.pickMusicFolder();
                                if (path == null || path.isEmpty) return;
                                final added = await controller.addMusicFolder(
                                  path,
                                );
                                if (!context.mounted) return;
                                showPhoenixSnack(
                                  context,
                                  added > 0
                                      ? 'Added folder · $added songs indexed'
                                      : 'Added folder: $path',
                                  icon: Icons.folder_rounded,
                                );
                              },
                            ),
                            const _RowDivider(),
                            const SizedBox(height: 4),
                            _SettingRow(
                              icon: Icons.refresh_rounded,
                              title: 'Rescan folders',
                              subtitle: controller.isScanningLibrary
                                  ? 'Scanning in progress…'
                                  : controller.isWatchingLibrary
                                  ? 'Folders are watched live · rescan now.'
                                  : 'Re-index every configured folder now.',
                              trailing: PhoenixButton(
                                label: controller.isScanningLibrary
                                    ? 'Scanning…'
                                    : 'Rescan',
                                height: 34,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                fontSize: 11.5,
                                style: PhoenixButtonStyle.outline,
                                onPressed: controller.isScanningLibrary
                                    ? null
                                    : () async {
                                        await controller.scanLibraryFolders();
                                        if (!context.mounted) return;
                                        showPhoenixSnack(
                                          context,
                                          'Library rescanned · ${controller.allSongs.length} songs',
                                          icon: Icons.check_circle_rounded,
                                        );
                                      },
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  Icons.offline_bolt_rounded,
                                  size: 14,
                                  color: phoenix.contentWeak,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${controller.allSongs.length} songs · ${controller.allAlbums.length} albums · ${formatLongDuration(controller.libraryTotalDuration)}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: phoenix.contentWeak,
                                  ),
                                ),
                                const Spacer(),
                                PhoenixButton(
                                  label: 'Rescan',
                                  icon: Icons.refresh_rounded,
                                  height: 34,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  fontSize: 11.5,
                                  style: PhoenixButtonStyle.ghost,
                                  onPressed: () => showPhoenixSnack(
                                    context,
                                    'Library is up to date',
                                    icon: Icons.check_circle_rounded,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    );

                    if (!wide) {
                      return Column(
                        children: [left, const SizedBox(height: 18), right],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: left),
                        const SizedBox(width: 18),
                        Expanded(child: right),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),
                _AboutCard(controller: controller),
                const SizedBox(height: 14),
                Text(
                  'Phoenix Player for Windows · version $kAppVersion',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: phoenix.contentWeak),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PhoenixTextureButton extends StatelessWidget {
  const PhoenixTextureButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(100),
          onTap: onTap,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: hovered
                  ? phoenix.contentMain.withValues(alpha: 0.08)
                  : phoenix.bgOverlay.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(100),
              border: Border.all(
                color: phoenix.contentMain.withValues(alpha: 0.09),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: phoenix.contentSoft),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: phoenix.contentSoft,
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

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Container(
      decoration: BoxDecoration(
        color: phoenix.bgOverlay.withValues(
          alpha: phoenix.isDark ? 0.42 : 0.55,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.texts.titleMedium?.copyWith(fontSize: 15.5),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11, color: phoenix.contentWeak),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.stacked = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: phoenix.contentMain,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.35,
            color: phoenix.contentWeak,
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Row(
        crossAxisAlignment: stacked
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: phoenix.contentMain.withValues(alpha: 0.05),
            ),
            child: Icon(icon, size: 17, color: phoenix.contentSoft),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      text,
                      if (trailing != null) ...[
                        const SizedBox(height: 12),
                        trailing!,
                      ],
                    ],
                  )
                : text,
          ),
          if (!stacked && trailing != null) ...[
            const SizedBox(width: 14),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 56, right: 10),
      child: Container(
        height: 1,
        color: context.phoenix.contentMain.withValues(alpha: 0.05),
      ),
    );
  }
}

class _ThemeSwitch extends StatelessWidget {
  const _ThemeSwitch({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: phoenix.contentMain.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.07)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ThemeOption(
            label: 'Dark',
            icon: Icons.dark_mode_rounded,
            selected: controller.themeMode == ThemeMode.dark,
            onTap: () => controller.themeMode = ThemeMode.dark,
          ),
          _ThemeOption(
            label: 'Light',
            icon: Icons.light_mode_rounded,
            selected: controller.themeMode == ThemeMode.light,
            onTap: () => controller.themeMode = ThemeMode.light,
          ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return InkWell(
      splashFactory: NoSplash.splashFactory,
      borderRadius: BorderRadius.circular(100),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? phoenix.brandContent.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(100),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? phoenix.brandContent : phoenix.contentWeak,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? phoenix.brandContent : phoenix.contentWeak,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccentPicker extends StatelessWidget {
  const _AccentPicker({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        for (final accent in PhoenixAccent.values)
          _AccentSwatch(
            accent: accent,
            selected: controller.accent == accent,
            dark: phoenix.isDark,
            onTap: () => controller.accent = accent,
          ),
      ],
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.accent,
    required this.selected,
    required this.dark,
    required this.onTap,
  });

  final PhoenixAccent accent;
  final bool selected;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = PhoenixPalette.resolve(
      accent,
      dark ? Brightness.dark : Brightness.light,
    );
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected
                ? palette.brandContent.withValues(alpha: 0.12)
                : hovered
                ? context.phoenix.contentMain.withValues(alpha: 0.04)
                : Colors.transparent,
            border: selected
                ? Border.all(color: palette.brandContent.withValues(alpha: 0.5))
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    // Black's brand gradient is near-white in dark mode;
                    // show charcoal so the swatch reads as black.
                    colors: accent == PhoenixAccent.black
                        ? const [Color(0xFF3A3A44), Color(0xFF141419)]
                        : [palette.brandContent, palette.brandMain],
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: palette.isDark ? palette.bgMain : Colors.white,
                      )
                    : null,
              ),
              const SizedBox(width: 7),
              Text(
                accent.label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? palette.brandContent
                      : context.phoenix.contentSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-player background settings: colour-only backgrounds — the
/// ambient cover gradient, a chosen preset gradient, or a flat solid
/// colour. (An earlier corner-image mode was removed for release:
/// backgrounds are gradients/solid colours only.)
class _PlayerBackgroundCard extends StatelessWidget {
  const _PlayerBackgroundCard({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final mode = controller.playerBackgroundMode;
    return _SettingsCard(
      title: 'Player background',
      subtitle: 'A gradient or a flat colour behind the player.',
      children: [
        _SettingRow(
          icon: Icons.wallpaper_rounded,
          title: 'Background style',
          subtitle: switch (mode) {
            PlayerBackgroundMode.standard =>
              'The classic ambient glow from the current cover.',
            PlayerBackgroundMode.gradient =>
              'A chosen gradient behind the player controls.',
            PlayerBackgroundMode.solid =>
              'One flat colour behind the player controls.',
          },
          stacked: true,
          trailing: _BackgroundModeSwitch(controller: controller),
        ),
        if (mode != PlayerBackgroundMode.standard) ...[
          const _RowDivider(),
          _SettingRow(
            icon: Icons.gradient_rounded,
            title: mode == PlayerBackgroundMode.solid
                ? 'Solid colour'
                : 'Gradient',
            subtitle: 'Ambient follows the current cover palette.',
            stacked: true,
            trailing: _GradientPresetPicker(controller: controller),
          ),
        ],
      ],
    );
  }
}

class _BackgroundModeSwitch extends StatelessWidget {
  const _BackgroundModeSwitch({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: phoenix.contentMain.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: phoenix.contentMain.withValues(alpha: 0.07)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ThemeOption(
            label: 'Standard',
            icon: Icons.landscape_rounded,
            selected:
                controller.playerBackgroundMode ==
                PlayerBackgroundMode.standard,
            onTap: () => controller.setPlayerBackgroundMode(
              PlayerBackgroundMode.standard,
            ),
          ),
          _ThemeOption(
            label: 'Gradient',
            icon: Icons.gradient_rounded,
            selected:
                controller.playerBackgroundMode ==
                PlayerBackgroundMode.gradient,
            onTap: () => controller.setPlayerBackgroundMode(
              PlayerBackgroundMode.gradient,
            ),
          ),
          _ThemeOption(
            label: 'Solid',
            icon: Icons.circle_rounded,
            selected:
                controller.playerBackgroundMode == PlayerBackgroundMode.solid,
            onTap: () =>
                controller.setPlayerBackgroundMode(PlayerBackgroundMode.solid),
          ),
        ],
      ),
    );
  }
}

class _GradientPresetPicker extends StatelessWidget {
  const _GradientPresetPicker({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        for (var i = 0; i < backgroundGradientPresets.length; i++)
          _GradientSwatch(
            preset: backgroundGradientPresets[i],
            selected: controller.backgroundGradientPreset == i,
            onTap: () => controller.setBackgroundGradientPreset(i),
          ),
      ],
    );
  }
}

class _GradientSwatch extends StatelessWidget {
  const _GradientSwatch({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final BackgroundGradientPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    // Ambient has no fixed palette (it follows the cover): preview it
    // with the deep chrome tones instead of brand colors, which render
    // near-white under the black accent in dark mode.
    final colors = preset.colors.isEmpty
        ? [phoenix.bgOverlayTop, phoenix.brandBg]
        : preset.colors;
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected
                ? phoenix.brandContent.withValues(alpha: 0.12)
                : hovered
                ? phoenix.contentMain.withValues(alpha: 0.04)
                : Colors.transparent,
            border: selected
                ? Border.all(color: phoenix.brandContent.withValues(alpha: 0.5))
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 22,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        size: 12,
                        // Pale ambient preview in light mode needs a
                        // dark check; dark preset gradients keep white.
                        color: preset.colors.isEmpty && !phoenix.isDark
                            ? phoenix.bgMain
                            : Colors.white,
                      )
                    : null,
              ),
              const SizedBox(width: 7),
              Text(
                preset.name,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? phoenix.brandContent : phoenix.contentSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EqualizerSummary extends StatelessWidget {
  const _EqualizerSummary({required this.controller, required this.onTap});

  final PhoenixController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: hovered
                  ? phoenix.contentMain.withValues(alpha: 0.04)
                  : Colors.transparent,
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: phoenix.brandContent.withValues(alpha: 0.1),
                  ),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    size: 17,
                    color: phoenix.brandContent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Equalizer',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: phoenix.contentMain,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${controller.eqPreset} · ${controller.eqEnabled ? 'enabled' : 'off'} · saved on this device',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: phoenix.contentWeak,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 104,
                  height: 26,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (var i = 0; i < controller.eqBands.length; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 1.6,
                            ),
                            child: Container(
                              height: 5 + controller.eqBands[i] * 21,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                color: controller.eqEnabled
                                    ? phoenix.brandContent.withValues(
                                        alpha:
                                            0.35 + controller.eqBands[i] * 0.5,
                                      )
                                    : phoenix.contentWeak.withValues(
                                        alpha: 0.3,
                                      ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: phoenix.contentWeak,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LibraryFolder extends StatelessWidget {
  const _LibraryFolder({
    required this.label,
    required this.path,
    required this.icon,
    required this.count,
    this.onRemove,
  });

  final String label;
  final String path;
  final IconData icon;
  final int count;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: phoenix.contentMain.withValues(alpha: 0.05),
            ),
            child: Icon(icon, size: 17, color: phoenix.contentSoft),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: phoenix.contentMain,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '$count songs',
                      style: TextStyle(
                        fontSize: 9.5,
                        color: phoenix.contentWeak,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: phoenix.contentWeak,
                    fontFamily: 'Consolas',
                  ),
                ),
              ],
            ),
          ),
          PhoenixIconButton(
            icon: Icons.folder_open_rounded,
            tooltip: 'Open folder',
            size: 30,
            iconSize: 15,
            onTap: () => showPhoenixSnack(
              context,
              'Picked up from $path',
              icon: Icons.folder_rounded,
            ),
          ),
          if (onRemove != null)
            PhoenixIconButton(
              icon: Icons.folder_off_rounded,
              tooltip: 'Remove folder',
              size: 30,
              iconSize: 15,
              onTap: onRemove,
            ),
        ],
      ),
    );
  }
}

class _LibraryFolderAddButton extends StatelessWidget {
  const _LibraryFolderAddButton({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: phoenix.contentMain.withValues(alpha: 0.05),
            ),
            child: Icon(Icons.folder, size: 17, color: phoenix.contentSoft),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Add music folder',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: phoenix.contentMain,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Browse for folders containing music files',
                  style: TextStyle(fontSize: 9.5, color: phoenix.contentWeak),
                ),
              ],
            ),
          ),
          PhoenixButton(
            label: 'Select',
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            fontSize: 10.5,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.controller});

  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            phoenix.brandBg.withValues(alpha: 0.85),
            phoenix.bgOverlay.withValues(alpha: 0.55),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: phoenix.brandContent.withValues(alpha: 0.1)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              // Stack below 760: at ~712 the wide Row (brand + text + actions)
              // overflowed by ~51px at the minimum window size.
              final narrow = constraints.maxWidth < 760;
              final brand = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const PhoenixBird(size: 40),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Phoenix Player',
                        style: context.texts.titleMedium?.copyWith(
                          fontFamily: kDisplayFont,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Version $kAppVersion · Windows x64',
                        style: TextStyle(
                          fontSize: 10,
                          color: phoenix.contentWeak,
                        ),
                      ),
                    ],
                  ),
                ],
              );
              final actions = Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PhoenixButton(
                    label: 'Check for updates',
                    icon: Icons.system_update_rounded,
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    fontSize: 11.5,
                    style: PhoenixButtonStyle.tonal,
                    onPressed: () =>
                        unawaited(_checkForUpdates(context, controller)),
                  ),
                  PhoenixButton(
                    label: 'Keyboard shortcuts',
                    icon: Icons.keyboard_rounded,
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    fontSize: 11.5,
                    style: PhoenixButtonStyle.tonal,
                    onPressed: () => showPhoenixShortcutsDialog(context),
                  ),
                  PhoenixButton(
                    label: 'Licences',
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    fontSize: 11.5,
                    style: PhoenixButtonStyle.outline,
                    onPressed: () => showLicensePage(
                      context: context,
                      applicationName: 'Phoenix Player for Windows',
                      applicationVersion: kAppVersion,
                      applicationIcon: const Padding(
                        padding: EdgeInsets.all(8),
                        child: PhoenixBird(size: 42),
                      ),
                    ),
                  ),
                ],
              );
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    brand,
                    const SizedBox(height: 16),
                    Text(
                      'A desktop music player for your own library. Tag reading, artwork and playlists all stay on this device — nothing is uploaded anywhere.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: phoenix.contentSoft,
                      ),
                    ),
                    const SizedBox(height: 14),
                    actions,
                  ],
                );
              }
              return Row(
                children: [
                  brand,
                  const SizedBox(width: 26),
                  Expanded(
                    child: Text(
                      'A desktop music player for your own library. Tag reading, artwork and playlists all stay on this device — nothing is uploaded anywhere.',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: phoenix.contentSoft,
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  actions,
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          const _FollowDeveloperRow(),
        ],
      ),
    );
  }
}

/// Developer's social links (Settings → About footer): GitHub,
/// Telegram and Instagram icon tiles that open in the default
/// browser. Tooltips carry the full handle/URL.
class _FollowDeveloperRow extends StatelessWidget {
  const _FollowDeveloperRow();

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'FOLLOW THE DEVELOPER',
          style: TextStyle(
            fontSize: 9.5,
            letterSpacing: 1.8,
            fontWeight: FontWeight.w700,
            color: phoenix.contentWeak,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SocialTile(
              pathData: kGithubPathData,
              tooltip: 'GitHub · github.com/mmdphoenixa',
              color: phoenix.contentMain,
              url: 'https://github.com/mmdphoenixa',
            ),
            _SocialTile(
              pathData: kTelegramPathData,
              tooltip: 'Telegram · t.me/mmd_phoenix_a',
              color: const Color(0xFF26A5E4),
              url: 'https://t.me/mmd_phoenix_a',
            ),
            _SocialTile(
              pathData: kInstagramPathData,
              tooltip: 'Instagram · instagram.com/mmd_phoenix_a',
              color: const Color(0xFFE1306C),
              url: 'https://www.instagram.com/mmd_phoenix_a/',
              gradient: true,
            ),
          ],
        ),
      ],
    );
  }
}

/// One social icon tile: rounded dark square with the real brand
/// glyph (simple-icons path data rendered by [_BrandGlyphPainter] —
/// no generic Material substitutes), opens [url] in the default
/// browser on tap.
class _SocialTile extends StatelessWidget {
  const _SocialTile({
    required this.pathData,
    required this.tooltip,
    required this.color,
    required this.url,
    this.gradient = false,
  });

  final String pathData;
  final String tooltip;
  final Color color;
  final String url;
  final bool gradient;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () => unawaited(openExternalUrl(url)),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: phoenix.bgOverlay.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: phoenix.contentMain.withValues(alpha: 0.10),
            ),
          ),
          child: Center(
            child: BrandGlyph(
              pathData: pathData,
              color: color,
              gradient: gradient,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}
