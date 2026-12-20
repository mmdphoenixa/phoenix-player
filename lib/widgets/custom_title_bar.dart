import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../theme/phoenix_theme.dart';

/// Custom title bar for frameless window with window controls.
class CustomTitleBar extends StatefulWidget {
  const CustomTitleBar({
    super.key,
    this.title = 'Phoenix Player',
    this.onMenuPressed,
    this.onToggleMini,
    this.showMenuButton = true,
    this.actions = const [],
  });

  final String title;
  final VoidCallback? onMenuPressed;

  /// Shows a mini-mode button among the window controls (top of page).
  final VoidCallback? onToggleMini;
  final bool showMenuButton;
  final List<Widget> actions;

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();

  /// Height of the title bar.
  static const double height = 40;
}

class _CustomTitleBarState extends State<CustomTitleBar> {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    _checkMaximized();
  }

  Future<void> _checkMaximized() async {
    try {
      final maximized = await windowManager.isMaximized();
      if (mounted) setState(() => _maximized = maximized);
    } catch (_) {
      // No window_manager plugin (tests/web): keep the default icon.
    }
  }

  Future<void> _minimize() async {
    await windowManager.minimize();
  }

  Future<void> _toggleMaximize() async {
    if (_maximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
    setState(() => _maximized = !_maximized);
  }

  Future<void> _close() async {
    await windowManager.close();
  }

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;

    return Material(
      color: Colors.transparent,
      child: Container(
        height: CustomTitleBar.height,
        decoration: BoxDecoration(
          // Matches the sidebar chrome (deep accent shade in dark mode);
          // chromeBg already resolves to bgMain in light mode.
          color: phoenix.chromeBg.withValues(alpha: 0.95),
          border: Border(
            bottom: BorderSide(
              color: phoenix.contentMain.withValues(alpha: 0.06),
            ),
          ),
        ),
        child: Row(
          children: [
            // Draggable area (left side)
            if (widget.showMenuButton)
              _DragArea(
                child: IconButton(
                  icon: const Icon(Icons.menu_rounded, size: 20),
                  onPressed: widget.onMenuPressed,
                  tooltip: 'Menu',
                  color: phoenix.contentMain,
                ),
              )
            else
              const SizedBox(width: 48),

            // Title area (draggable)
            Expanded(
              child: _DragArea(
                child: Center(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                      color: phoenix.contentSoft,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),

            // Window controls (right side)
            _WindowControls(
              maximized: _maximized,
              onMinimize: _minimize,
              onMaximize: _toggleMaximize,
              onClose: _close,
              onToggleMini: widget.onToggleMini,
            ),
          ],
        ),
      ),
    );
  }
}

/// Draggable area for moving the window.
class _DragArea extends StatelessWidget {
  const _DragArea({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => windowManager.startDragging(),
      onDoubleTap: () => windowManager.isMaximized().then((max) {
        if (max) {
          windowManager.unmaximize();
        } else {
          windowManager.maximize();
        }
      }),
      child: child,
    );
  }
}

/// Window control buttons (mini mode, minimize, maximize, close).
class _WindowControls extends StatelessWidget {
  const _WindowControls({
    required this.maximized,
    required this.onMinimize,
    required this.onMaximize,
    required this.onClose,
    this.onToggleMini,
  });

  final bool maximized;
  final VoidCallback onMinimize;
  final VoidCallback onMaximize;
  final VoidCallback onClose;
  final VoidCallback? onToggleMini;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onToggleMini != null)
          _ControlButton(
            icon: Icons.picture_in_picture_alt_rounded,
            tooltip: 'Mini mode',
            onPressed: onToggleMini!,
          ),
        _ControlButton(
          icon: Icons.remove_rounded,
          tooltip: 'Minimize',
          onPressed: onMinimize,
        ),
        _ControlButton(
          icon: maximized
              ? Icons.crop_free_rounded
              : Icons.aspect_ratio_rounded,
          tooltip: maximized ? 'Restore' : 'Maximize',
          onPressed: onMaximize,
        ),
        _ControlButton(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          onPressed: onClose,
          isClose: true,
        ),
      ],
    );
  }
}

class _ControlButton extends StatefulWidget {
  const _ControlButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isClose = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isClose;

  @override
  State<_ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<_ControlButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final phoenix = context.phoenix;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            onTap: widget.onPressed,
            child: Container(
              width: 46,
              height: CustomTitleBar.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.isClose && _hovered
                    ? const Color(0xFFE81123)
                    : _hovered
                    ? phoenix.contentMain.withValues(alpha: 0.1)
                    : Colors.transparent,
              ),
              child: Icon(
                widget.icon,
                size: widget.isClose ? 12 : 14,
                color: widget.isClose && _hovered
                    ? Colors.white
                    : phoenix.contentMain,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
