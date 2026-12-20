import 'package:flutter/material.dart';

import '../services/library_scanner.dart';
import '../state/phoenix_controller.dart';
import '../theme/phoenix_theme.dart';
import 'common.dart';

Future<void> showPhoenixEqualizerDialog(
  BuildContext context,
  PhoenixController controller,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => _PhoenixDialogShell(
      child: AnimatedBuilder(
        animation: controller.eqListenable,
        builder: (context, _) => _EqualizerBody(controller: controller),
      ),
    ),
  );
}

Future<void> showPhoenixSleepTimerDialog(
  BuildContext context,
  PhoenixController controller,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => _PhoenixDialogShell(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => _SleepTimerBody(controller: controller),
      ),
    ),
  );
}

/// First-run prompt: asks for the music folder when none is configured yet.
/// Resolves after the dialog closes; shows a confirmation snack when a
/// folder was added and indexed.
Future<void> showFirstRunFolderDialog(
  BuildContext context,
  PhoenixController controller,
) async {
  final added = await showDialog<int>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (context) =>
        _PhoenixDialogShell(child: _FirstRunFolderBody(controller: controller)),
  );
  if (added == null || !context.mounted) return;
  showPhoenixSnack(
    context,
    added > 0
        ? 'Folder added · $added songs indexed'
        : 'Folder added — no supported audio files found in it',
    icon: Icons.check_circle_rounded,
  );
}

Future<void> showPhoenixShortcutsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (context) => const _PhoenixDialogShell(child: _ShortcutsBody()),
  );
}

class _PhoenixDialogShell extends StatelessWidget {
  const _PhoenixDialogShell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 560,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: phoenix.isDark ? phoenix.bgOverlayTop : phoenix.bgOverlay,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: phoenix.contentMain.withValues(alpha: 0.08),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 24,
              offset: const Offset(0, 24),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class _DialogHeader extends StatelessWidget {
  const _DialogHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                phoenix.brandContent.withValues(alpha: 0.2),
                phoenix.brandContent.withValues(alpha: 0.06),
              ],
            ),
          ),
          child: Icon(icon, size: 21, color: phoenix.brandContent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.texts.titleLarge),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: phoenix.contentWeak,
                ),
              ),
            ],
          ),
        ),
        PhoenixIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          size: 34,
          iconSize: 18,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _FirstRunFolderBody extends StatefulWidget {
  const _FirstRunFolderBody({required this.controller});

  final PhoenixController controller;

  @override
  State<_FirstRunFolderBody> createState() => _FirstRunFolderBodyState();
}

class _FirstRunFolderBodyState extends State<_FirstRunFolderBody> {
  final TextEditingController _path = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final picked = await LibraryScanner.pickMusicFolder();
    if (!mounted || picked == null || picked.isEmpty) return;
    setState(() {
      _path.text = picked;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final path = _path.text.trim();
    if (path.isEmpty) {
      setState(() => _error = 'Enter a folder path or use Browse first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final exists = await LibraryScanner.directoryExists(path);
    if (!mounted) return;
    if (!exists) {
      setState(() {
        _busy = false;
        _error = 'That folder does not exist on this PC. Check the path.';
      });
      return;
    }
    final added = await widget.controller.addMusicFolder(path);
    if (!mounted) return;
    Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _DialogHeader(
            icon: Icons.folder_open_rounded,
            title: 'Where is your music?',
            subtitle:
                'Phoenix keeps your library right on this PC. Choose the '
                'folder your music lives in — MP3, FLAC, WAV, OGG, M4A, '
                'AAC and Opus files are indexed automatically.',
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _path,
                  enabled: !_busy,
                  autofocus: true,
                  onSubmitted: (_) => _submit(),
                  style: TextStyle(fontSize: 13, color: phoenix.contentMain),
                  decoration: InputDecoration(
                    hintText: r'C:\Users\you\Music',
                    hintStyle: TextStyle(
                      color: phoenix.contentWeak,
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: phoenix.bgMain.withValues(alpha: 0.5),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: phoenix.contentMain.withValues(alpha: 0.08),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: phoenix.brandContent.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              PhoenixButton(
                label: 'Browse',
                icon: Icons.folder_open_rounded,
                height: 46,
                fontSize: 12.5,
                onPressed: _busy ? null : _browse,
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: Color(0xFFFF8A80)),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(
                  'Skip for now',
                  style: TextStyle(color: phoenix.contentSoft, fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 6),
              PhoenixButton(
                label: _busy ? 'Indexing…' : 'Add this folder',
                icon: Icons.check_rounded,
                height: 40,
                fontSize: 12.5,
                onPressed: _busy ? null : _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EqualizerBody extends StatelessWidget {
  const _EqualizerBody({required this.controller});
  final PhoenixController controller;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    final enabled = controller.eqEnabled;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DialogHeader(
            icon: Icons.graphic_eq_rounded,
            title: 'Equalizer',
            subtitle: 'Six bands plus bass, shaped by ear. Settings are saved on this device; the Windows audio engine does not apply EQ processing yet.',
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                'Enable equalizer',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: phoenix.contentMain,
                ),
              ),
              const Spacer(),
              Switch(
                value: controller.eqEnabled,
                onChanged: controller.setEqEnabled,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Opacity(
            opacity: enabled ? 1 : 0.4,
            child: IgnorePointer(
              ignoring: !enabled,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 18, 8, 10),
                decoration: BoxDecoration(
                  color: phoenix.bgMain.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: phoenix.contentMain.withValues(alpha: 0.05),
                  ),
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: 150,
                      child: Row(
                        children: [
                          for (
                            var i = 0;
                            i < PhoenixController.eqLabels.length;
                            i++
                          )
                            Expanded(
                              child: Column(
                                children: [
                                  Expanded(
                                    child: RotatedBox(
                                      quarterTurns: 3,
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 3,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                                enabledThumbRadius: 5.5,
                                              ),
                                          overlayShape:
                                              const RoundSliderOverlayShape(
                                                overlayRadius: 13,
                                              ),
                                        ),
                                        child: Slider(
                                          value: controller.eqBands[i],
                                          activeColor: phoenix.brandContent,
                                          inactiveColor: phoenix.contentMain
                                              .withValues(alpha: 0.1),
                                          onChanged: (value) =>
                                              controller.setEqBand(i, value),
                                          onChangeEnd: (_) =>
                                              controller.persistEq(),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    PhoenixController.eqLabels[i],
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: phoenix.contentWeak,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 1,
                      color: phoenix.contentMain.withValues(alpha: 0.05),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _BoostSwitch(
                          label: 'Bass boost',
                          value: controller.bassBoost,
                          onChanged: controller.setBassBoost,
                        ),
                        const SizedBox(width: 22),
                        _BoostSwitch(
                          label: 'Virtualiser',
                          value: controller.virtualizer,
                          onChanged: controller.setVirtualizer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text(
                          'Bass',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: phoenix.contentMain,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Slider(
                            value: controller.eqBass,
                            onChanged: controller.setEqBass,
                            onChangeEnd: (_) => controller.persistEq(),
                          ),
                        ),
                        SizedBox(
                          width: 38,
                          child: Text(
                            '${(controller.eqBass * 100).round()}%',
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
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'PRESETS',
            style: TextStyle(
              fontSize: 9,
              letterSpacing: 1.8,
              fontWeight: FontWeight.w700,
              color: phoenix.contentWeak,
            ),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final preset in PhoenixController.eqPresets.keys)
                PhoenixChip(
                  label: preset,
                  small: true,
                  selected: controller.eqPreset == preset,
                  onTap: () => controller.applyEqPreset(preset),
                ),
              if (controller.eqPreset == 'Custom')
                const PhoenixChip(label: 'Custom', small: true, selected: true),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              TextButton(
                onPressed: controller.resetEqualizer,
                child: Text(
                  'Reset',
                  style: TextStyle(fontSize: 12, color: phoenix.contentSoft),
                ),
              ),
              const Spacer(),
              PhoenixButton(
                label: 'Done',
                height: 38,
                fontSize: 12.5,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BoostSwitch extends StatelessWidget {
  const _BoostSwitch({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: phoenix.contentSoft)),
        const SizedBox(width: 6),
        Transform.scale(
          scale: 0.8,
          child: Switch(value: value, onChanged: onChanged),
        ),
      ],
    );
  }
}

class _SleepTimerBody extends StatelessWidget {
  const _SleepTimerBody({required this.controller});
  final PhoenixController controller;

  static const _options = [5, 10, 15, 30, 45, 60];

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DialogHeader(
            icon: Icons.bedtime_rounded,
            title: 'Sleep timer',
            subtitle: 'Let the music fade away when the night gets quiet.',
          ),
          const SizedBox(height: 20),
          if (controller.sleepActive)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: phoenix.brandContent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: phoenix.brandContent.withValues(alpha: 0.16),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.nights_stay_rounded,
                    size: 17,
                    color: phoenix.brandContent,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    controller.sleepAtTrackEnd
                        ? 'Stops at end of track'
                        : 'Stops in ${controller.sleepLabel ?? 'a moment'}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: phoenix.brandContent,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: controller.cancelSleepTimer,
                    child: Text(
                      'Turn off',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: phoenix.contentSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - 2 * 10) / 3;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final minutes in _options)
                    SizedBox(
                      width: width,
                      child: _SleepOption(
                        label: '$minutes min',
                        icon: Icons.timer_outlined,
                        onTap: () {
                          controller.startSleepTimer(
                            Duration(minutes: minutes),
                          );
                          Navigator.of(context).pop();
                          showPhoenixSnack(
                            context,
                            'Sleep timer set for $minutes minutes',
                            icon: Icons.bedtime_rounded,
                          );
                        },
                      ),
                    ),
                  SizedBox(
                    width: width,
                    child: _SleepOption(
                      label: 'End of track',
                      icon: Icons.music_note_rounded,
                      onTap: () {
                        controller.sleepAtEndOfTrack();
                        Navigator.of(context).pop();
                        showPhoenixSnack(
                          context,
                          'Playback stops when this song ends',
                          icon: Icons.bedtime_rounded,
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            'Pick a countdown to pause playback after a while — the volume fades out in the last 5 seconds — or “End of track” to pause when the current song finishes. Nothing plays again until you press play.',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.5,
              color: phoenix.contentWeak,
            ),
          ),
        ],
      ),
    );
  }
}

class _SleepOption extends StatelessWidget {
  const _SleepOption({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: hovered
                  ? phoenix.brandContent.withValues(alpha: 0.08)
                  : phoenix.bgMain.withValues(alpha: 0.28),
              border: Border.all(
                color: hovered
                    ? phoenix.brandContent.withValues(alpha: 0.25)
                    : phoenix.contentMain.withValues(alpha: 0.06),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 15, color: phoenix.contentSoft),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: phoenix.contentMain,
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

class _ShortcutsBody extends StatelessWidget {
  const _ShortcutsBody();

  static const _groups = [
    (
      'Playback',
      [
        ('Space', 'Play / pause'),
        ('Ctrl ← / →', 'Previous / next track'),
        ('← / →', 'Seek 5 seconds'),
        ('↑ / ↓', 'Volume up / down'),
        ('M', 'Mute'),
        ('L', 'Like the current song'),
        ('S', 'Toggle shuffle'),
        ('R', 'Cycle repeat mode'),
      ],
    ),
    (
      'Navigate',
      [
        ('Ctrl F', 'Search library'),
        ('Ctrl 1 – 4', 'Home, Music, Playlists, Settings'),
        ('P', 'Open the full player'),
        ('Q', 'Open the queue'),
        ('E', 'Open the equalizer'),
        ('T', 'Toggle light / dark'),
        ('Esc', 'Close overlays'),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _DialogHeader(
            icon: Icons.keyboard_rounded,
            title: 'Keyboard shortcuts',
            subtitle: 'Everything is one keystroke away. A mouse still works, of course.',
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var g = 0; g < _groups.length; g++) ...[
                if (g > 0) const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _groups[g].$1.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9,
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w700,
                          color: phoenix.contentWeak,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final shortcut in _groups[g].$2)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Row(
                            children: [
                              Container(
                                constraints: const BoxConstraints(minWidth: 54),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  color: phoenix.contentMain.withValues(
                                    alpha: 0.06,
                                  ),
                                  border: Border.all(
                                    color: phoenix.contentMain.withValues(
                                      alpha: 0.08,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  shortcut.$1,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: phoenix.contentSoft,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  shortcut.$2,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: phoenix.contentWeak,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
