import 'package:flutter/material.dart';
import 'package:phamijam/models/playlist.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/section_header.dart';
import 'package:provider/provider.dart';

class QuickAccessRow extends StatelessWidget {
  const QuickAccessRow({super.key, required this.onOpenPlaylist});

  final ValueChanged<Playlist> onOpenPlaylist;

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final settings = context.watch<SettingsProvider>();

    final byId = {
      for (final p in [...library.userPlaylists, ...library.mixedPlaylists])
        if (!settings.isPlaylistHidden(p.id)) p.id: p,
    };
    final pinned = [
      for (final id in library.pinnedPlaylistIds)
        if (byId[id] != null) byId[id]!,
    ];
    if (pinned.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: 'Quick access'),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final tileWidth = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final playlist in pinned)
                  SizedBox(
                    width: tileWidth,
                    child: _QuickCard(
                      title: playlist.title,
                      onTap: () => onOpenPlaylist(playlist),
                      cover: NetworkThumbnail(
                        url: playlist.coverImageUrl,
                        width: 52,
                        height: 52,
                        iconSize: 20,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _QuickCard extends StatelessWidget {
  const _QuickCard({
    required this.title,
    required this.cover,
    required this.onTap,
  });

  final String title;
  final Widget cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(width: 52, height: 52, child: cover),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}
