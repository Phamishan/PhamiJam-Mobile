import 'package:flutter/material.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';

class TintedHeader extends StatelessWidget {
  const TintedHeader({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 4, 18, 22),
    this.borderRadius = const BorderRadius.vertical(
      bottom: Radius.circular(28),
    ),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      width: double.infinity,
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: borderRadius,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: colors.onPrimaryContainer),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onPrimaryContainer),
          child: child,
        ),
      ),
    );
  }
}

class OverlineLabel extends StatelessWidget {
  const OverlineLabel(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        color: color,
        fontSize: 11,
        letterSpacing: 1.4,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class ProfileHero extends StatelessWidget {
  const ProfileHero({
    super.key,
    required this.imageUrl,
    required this.overline,
    required this.title,
    this.subtitle = '',
    this.topBar,
  });

  final String imageUrl;
  final String overline;
  final String title;
  final String subtitle;
  final Widget? topBar;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final onHeader = colors.onPrimaryContainer;
    final topInset = MediaQuery.paddingOf(context).top;
    return TintedHeader(
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: topInset + 8,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: NetworkThumbnail(
                url: imageUrl,
                width: 220,
                height: 220,
                hiResSize: 440,
                borderRadius: BorderRadius.circular(999),
                iconSize: 56,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(12, topInset + 4, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                topBar ?? const HeaderBackButton(),
                const SizedBox(height: 160),
                OverlineLabel(overline, color: onHeader.withValues(alpha: 0.8)),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: onHeader,
                      fontSize: 34,
                      height: 1.08,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      subtitle,
                      style: TextStyle(
                        color: onHeader.withValues(alpha: 0.85),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HeaderBackButton extends StatelessWidget {
  const HeaderBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    final onHeader = Theme.of(context).colorScheme.onPrimaryContainer;
    return IconButton.filledTonal(
      tooltip: '',
      onPressed: () => Navigator.of(context).maybePop(),
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.2),
        foregroundColor: onHeader,
      ),
      icon: const Icon(Icons.arrow_back_rounded),
    );
  }
}

class PlaybackModeButton extends StatelessWidget {
  const PlaybackModeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;
  final String? tooltip;

  static const _duration = Duration(milliseconds: 260);
  static const _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final background = active ? colors.primary : colors.surfaceContainerHigh;
    var foreground = active ? colors.onPrimary : colors.onSurface;
    if (!enabled) foreground = foreground.withValues(alpha: 0.4);

    return Tooltip(
      message: tooltip ?? label,
      child: Semantics(
        button: true,
        toggled: active,
        label: label,
        child: AnimatedContainer(
          duration: _duration,
          curve: _curve,
          height: 40,
          decoration: ShapeDecoration(
            color: background,
            shape: const StadiumBorder(),
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: AnimatedPadding(
                duration: _duration,
                curve: _curve,
                padding: EdgeInsets.symmetric(horizontal: active ? 10 : 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: _duration,
                      child: Icon(
                        icon,
                        key: ValueKey(icon),
                        size: 20,
                        color: foreground,
                      ),
                    ),
                    ClipRect(
                      child: AnimatedAlign(
                        duration: _duration,
                        curve: _curve,
                        alignment: Alignment.centerLeft,
                        widthFactor: active ? 0 : 1,
                        child: AnimatedOpacity(
                          duration: _duration,
                          opacity: active ? 0 : 1,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                color: foreground,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ShuffleButton extends StatelessWidget {
  const ShuffleButton({super.key, required this.active, required this.onTap});

  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PlaybackModeButton(
      icon: Icons.shuffle_rounded,
      label: 'Shuffle',
      tooltip: '',
      active: active,
      onTap: onTap,
    );
  }
}

class RepeatButton extends StatelessWidget {
  const RepeatButton({super.key, required this.mode, required this.onTap});

  final PlayerRepeatMode mode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PlaybackModeButton(
      icon: mode == PlayerRepeatMode.one
          ? Icons.repeat_one_rounded
          : Icons.repeat_rounded,
      label: 'Repeat',
      tooltip: '',
      active: mode != PlayerRepeatMode.off,
      onTap: onTap,
    );
  }
}

class YourPlaysChip extends StatelessWidget {
  const YourPlaysChip({super.key, required this.plays, required this.label});

  final Future<int> plays;

  final String Function(int count) label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<int>(
      future: plays,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        if (count <= 0) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label(count),
            style: TextStyle(color: colors.onSurface, fontSize: 12),
          ),
        );
      },
    );
  }
}

class CoverCard extends StatelessWidget {
  const CoverCard({
    super.key,
    required this.imageUrl,
    required this.title,
    this.subtitle = '',
    required this.onTap,
    this.size = 140,
  });

  final String imageUrl;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: size,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NetworkThumbnail(
              url: imageUrl,
              width: size,
              height: size,
              hiResSize: 400,
              borderRadius: BorderRadius.circular(12),
              iconSize: 32,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
