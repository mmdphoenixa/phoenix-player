import 'package:flutter/material.dart';

import '../theme/phoenix_theme.dart';

/// Phoenix Player brand mark (assets/phoenix-pic/phoenix-player-logo.png).
/// The class keeps its historical name so existing call sites (sidebar
/// brand, splash, about card) pick up the new branding without churn.
class PhoenixBird extends StatelessWidget {
  const PhoenixBird({super.key, this.size = 32, this.glow = false});

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/phoenix-pic/phoenix-player-logo.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.high,
      semanticLabel: 'Phoenix Player',
    );
    if (!glow) return image;
    return Container(
      width: size * 1.35,
      height: size * 1.35,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            const Color(0xFF9B5CFF).withValues(alpha: 0.25),
            const Color(0xFF9B5CFF).withValues(alpha: 0.0),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: image,
    );
  }
}

/// "Phoenix Player" wordmark text, sized by [height] like the traced
/// vector wordmark it replaces.
class PhoenixWordmark extends StatelessWidget {
  const PhoenixWordmark({super.key, this.height = 22, this.color});

  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // Fitted into the same footprint as the old vector wordmark
    // (height * 120/32 wide) so sidebar/splash layouts are unchanged.
    return SizedBox(
      width: height * 120 / 32,
      height: height,
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        child: Text(
          'Phoenix Player',
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontFamily: kDisplayFont,
            fontSize: height * 0.92,
            height: 1.0,
            letterSpacing: 0.2,
            // Never underlined, whatever the ambient style provides
            // (the splash subtree has no Material ancestor).
            decoration: TextDecoration.none,
            color: color ?? Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
