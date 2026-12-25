import 'package:flutter/material.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:phamijam/services/haptics.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/pages/artist_page.dart';
import 'package:phamijam/pages/now_playing_page.dart';
import 'package:phamijam/pages/queue_page.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/widgets/glass_surface.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/remote_control_badge.dart';
import 'package:provider/provider.dart';

const double _kMiniPlayerHeight = 60;
const EdgeInsets _kMiniPlayerMargin = EdgeInsets.fromLTRB(20, 6, 20, 4);
final BorderRadius _kMiniPlayerRadius = BorderRadius.circular(
  _kMiniPlayerHeight / 2,
);
const double _kCoverSize = 42;
const double _kCoverInset = (_kMiniPlayerHeight - _kCoverSize) / 2;
const double _kCoverRadius = _kMiniPlayerHeight / 2 - _kCoverInset;

class MiniPlayer extends StatelessWidget {
  final bool compact;
  const MiniPlayer({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final swipeToDismiss = context
        .watch<SettingsProvider>()
        .miniPlayerSwipeToDismiss;
    return Consumer<PlayerProvider>(
      builder: (context, player, _) {
        final track = player.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final progress = player.duration.inMilliseconds == 0
            ? 0.0
            : player.position.inMilliseconds / player.duration.inMilliseconds;

        final capsule = GestureDetector(
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const NowPlayingPage())),
          child: _buildCapsule(context, player, track, progress, colorScheme),
        );
        if (compact) return capsule;

        return Dismissible(
          key: ValueKey('mini-player-${track.id}'),
          direction: swipeToDismiss
              ? DismissDirection.horizontal
              : DismissDirection.none,
          onDismissed: (_) {
            Haptics.swipe();
            player.dismissPlayback();
          },
          background: _DismissBackground(alignment: Alignment.centerLeft),
          secondaryBackground: _DismissBackground(
            alignment: Alignment.centerRight,
          ),
          child: Padding(padding: _kMiniPlayerMargin, child: capsule),
        );
      },
    );
  }

  Widget _buildCapsule(
    BuildContext context,
    PlayerProvider player,
    Track track,
    double progress,
    ColorScheme colorScheme,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      height: _kMiniPlayerHeight,
      child: GlassSurface(
        borderRadius: _kMiniPlayerRadius,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: _kMiniPlayerHeight / 2,
              right: _kMiniPlayerHeight / 2,
              bottom: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progress.clamp(0.0, 1.0),
                  minHeight: 3,
                  backgroundColor: colorScheme.onSurface.withValues(
                    alpha: 0.08,
                  ),
                  valueColor: AlwaysStoppedAnimation(colorScheme.primary),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(_kCoverInset, 0, 8, 0),
              child: Row(
                children: [
                  SizedBox(
                    width: _kCoverSize,
                    height: _kCoverSize,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        NetworkThumbnail(
                          url: track.thumbnailUrl,
                          width: _kCoverSize,
                          height: _kCoverSize,
                          borderRadius: BorderRadius.circular(_kCoverRadius),
                        ),
                        if (player.isRemoteControlling)
                          Positioned(
                            right: -4,
                            bottom: -4,
                            child: RemoteControlBadge(
                              deviceName:
                                  player.remoteSession?.deviceName ?? 'device',
                              size: 18,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: compact
                              ? textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                )
                              : textTheme.bodyLarge,
                        ),
                        if (compact)
                          Text(
                            cleanArtistName(track.artist),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          )
                        else
                          _buildArtistText(context, track),
                      ],
                    ),
                  ),
                  if (!compact)
                    _MiniPlayerIconButton(
                      icon: Icons.skip_previous_rounded,
                      onPressed: player.previous,
                      haptic: true,
                      color: colorScheme.onSurface,
                    ),
                  if (player.isLoadingTrack)
                    const SizedBox(
                      width: 34,
                      height: 34,
                      child: Padding(
                        padding: EdgeInsets.all(9),
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      ),
                    )
                  else
                    _MiniPlayerIconButton(
                      icon: player.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      onPressed: player.togglePlayPause,
                      color: colorScheme.onSurface,
                      size: 26,
                      haptic: true,
                      bounce: true,
                    ),
                  if (!compact) ...[
                    _MiniPlayerIconButton(
                      icon: Icons.skip_next_rounded,
                      onPressed: player.next,
                      haptic: true,
                      color: colorScheme.onSurface,
                    ),
                    _MiniPlayerIconButton(
                      icon: Icons.queue_music_rounded,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const QueuePage()),
                      ),
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DismissBackground extends StatelessWidget {
  final Alignment alignment;

  const _DismissBackground({required this.alignment});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: _kMiniPlayerMargin,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: alignment,
      decoration: BoxDecoration(
        color: colorScheme.error.withValues(alpha: 0.18),
        borderRadius: _kMiniPlayerRadius,
      ),
      child: Icon(Icons.close_rounded, color: colorScheme.error, size: 28),
    );
  }
}

class _MiniPlayerIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color color;
  final double size;
  final bool haptic;
  final bool bounce;

  const _MiniPlayerIconButton({
    required this.icon,
    required this.onPressed,
    required this.color,
    this.size = 22,
    this.haptic = false,
    this.bounce = false,
  });

  @override
  Widget build(BuildContext context) {
    final iconWidget = Icon(icon, color: color, size: size);
    return IconButton(
      onPressed: () {
        if (haptic) Haptics.tap();
        onPressed();
      },
      splashRadius: 22,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      icon: bounce ? PressBounce(child: iconWidget) : iconWidget,
    );
  }
}

Widget _buildArtistText(BuildContext context, Track track) {
  final onArtistTap = openArtistPageCallback(
    context,
    channelId: track.channelId,
    artistName: track.artist,
  );
  final artistText = Text(
    cleanArtistName(track.artist),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      decoration: onArtistTap == null ? null : TextDecoration.underline,
    ),
  );
  return onArtistTap == null
      ? artistText
      : GestureDetector(onTap: onArtistTap, child: artistText);
}

class FloatingPlayerSpacer extends StatelessWidget {
  const FloatingPlayerSpacer({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: MediaQuery.paddingOf(context).bottom);
}
