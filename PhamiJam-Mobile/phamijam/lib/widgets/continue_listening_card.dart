import 'package:flutter/material.dart';
import 'package:phamijam/pages/now_playing_page.dart';
import 'package:phamijam/pages/queue_page.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:provider/provider.dart';

class ContinueListeningCard extends StatelessWidget {
  const ContinueListeningCard({super.key});

  @override
  Widget build(BuildContext context) {
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    return Consumer<PlayerProvider>(
      builder: (context, player, _) {
        final track = player.currentTrack;
        if (track == null) return const SizedBox.shrink();
        final progress = player.duration.inMilliseconds == 0
            ? 0.0
            : (player.position.inMilliseconds / player.duration.inMilliseconds)
                  .clamp(0.0, 1.0);

        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: ArtworkTheme(
            imageUrl: artworkColors ? track.thumbnailUrl : null,
            child: Builder(
              builder: (context) {
                final colors = Theme.of(context).colorScheme;
                final onCard = colors.onPrimaryContainer;
                return GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const NowPlayingPage()),
                  ),
                  child: TintedHeader(
                    padding: const EdgeInsets.all(14),
                    borderRadius: BorderRadius.circular(18),
                    child: Row(
                      children: [
                        NetworkThumbnail(
                          url: track.thumbnailUrl,
                          width: 84,
                          height: 84,
                          hiResSize: 200,
                          borderRadius: BorderRadius.circular(12),
                          iconSize: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OverlineLabel(
                                player.isPlaying
                                    ? 'Now playing'
                                    : 'Continue listening',
                                color: onCard.withValues(alpha: 0.8),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: onCard,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: onCard.withValues(alpha: 0.85),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 3,
                                  color: onCard,
                                  backgroundColor: onCard.withValues(
                                    alpha: 0.25,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton.filled(
                              tooltip: '',
                              onPressed: player.togglePlayPause,
                              style: IconButton.styleFrom(
                                backgroundColor: onCard,
                                foregroundColor: colors.primaryContainer,
                              ),
                              icon: Icon(
                                player.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                            IconButton(
                              tooltip: '',
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const QueuePage(),
                                ),
                              ),
                              icon: Icon(
                                Icons.queue_music_rounded,
                                color: onCard,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
