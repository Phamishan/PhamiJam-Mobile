import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:phamijam/widgets/motion.dart';

const IconData kGlassBackIcon = Icons.arrow_back_ios_new_rounded;

class GlassSurface extends StatelessWidget {
  final BorderRadius borderRadius;
  final Widget child;

  final Color? tint;

  final bool shadow;

  const GlassSurface({
    super.key,
    required this.borderRadius,
    required this.child,
    this.tint,
    this.shadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final edge = tint != null || isDark ? Colors.white : Colors.black;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: tint,
              gradient: tint != null
                  ? null
                  : LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        colorScheme.surfaceContainerHighest.withValues(
                          alpha: isDark ? 0.62 : 0.72,
                        ),
                        colorScheme.surfaceContainer.withValues(
                          alpha: isDark ? 0.52 : 0.62,
                        ),
                      ],
                    ),
              border: Border.all(
                color: edge.withValues(
                  alpha: tint != null || isDark ? 0.14 : 0.06,
                ),
                width: 0.8,
              ),
            ),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool overImage;
  final double size;
  final double iconSize;
  final Color? iconColor;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.semanticLabel,
    this.overImage = false,
    this.size = 40,
    this.iconSize = 20,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        iconColor ??
        (overImage ? Colors.white : Theme.of(context).colorScheme.onSurface);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: PressBounce(
        child: SizedBox.square(
          dimension: size,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(size / 2),
            tint: overImage ? Colors.black.withValues(alpha: 0.3) : null,
            shadow: !overImage,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: Icon(icon, size: iconSize, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool overImage;

  const GlassBackButton({super.key, this.onPressed, this.overImage = false});

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: kGlassBackIcon,
      iconSize: 18,
      semanticLabel: 'Back',
      overImage: overImage,
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
    );
  }
}
