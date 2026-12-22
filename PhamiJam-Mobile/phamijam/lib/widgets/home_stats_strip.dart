import 'package:flutter/material.dart';
import 'package:phamijam/pages/jamstats_page.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/providers/library_provider.dart';

class HomeStatsStrip extends StatefulWidget {
  const HomeStatsStrip({super.key});

  @override
  State<HomeStatsStrip> createState() => _HomeStatsStripState();
}

class _HomeStatsStripState extends State<HomeStatsStrip> {
  late Future<WrappedStats> _stats = ListeningStats.lastSevenDays();
  int? _seenRecentCount;

  @override
  Widget build(BuildContext context) {
    final recent = context.select<LibraryProvider, int>(
      (l) => l.recentlyPlayed.length,
    );
    if (_seenRecentCount != null && _seenRecentCount != recent) {
      _stats = ListeningStats.lastSevenDays();
    }
    _seenRecentCount = recent;
    final colors = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: FutureBuilder<WrappedStats>(
        future: _stats,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null || data.isEmpty) {
            return const SizedBox(width: double.infinity);
          }
          final artist = data.topArtists.isEmpty ? null : data.topArtists.first;
          final song = data.topTracks.isEmpty ? null : data.topTracks.first;
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Material(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const JamstatsPage())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: _StatText(
                          caption: 'Last 7 days',
                          value: '${data.totalMinutes} min',
                          accent: true,
                        ),
                      ),
                      if (artist != null)
                        Expanded(
                          flex: 5,
                          child: _StatWithImage(
                            imageUrl: artist.thumbnailUrl,
                            round: true,
                            caption: 'Top artist',
                            value: artist.name,
                          ),
                        ),
                      if (song != null)
                        Expanded(
                          flex: 5,
                          child: _StatWithImage(
                            imageUrl: song.thumbnailUrl,
                            round: false,
                            caption: 'Top song',
                            value: song.name,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StatWithImage extends StatelessWidget {
  const _StatWithImage({
    required this.imageUrl,
    required this.round,
    required this.caption,
    required this.value,
  });

  final String imageUrl;
  final bool round;
  final String caption;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        NetworkThumbnail(
          url: imageUrl,
          width: 36,
          height: 36,
          hiResSize: 96,
          borderRadius: BorderRadius.circular(round ? 18 : 8),
          iconSize: 16,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatText(caption: caption, value: value),
        ),
      ],
    );
  }
}

class _StatText extends StatelessWidget {
  const _StatText({
    required this.caption,
    required this.value,
    this.accent = false,
  });

  final String caption;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: accent ? colors.primary : colors.onSurface,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
