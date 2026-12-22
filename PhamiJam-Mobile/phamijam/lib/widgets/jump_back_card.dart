import 'package:flutter/material.dart';
import 'package:phamijam/models/playlist.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:provider/provider.dart';

class JumpBackCard extends StatelessWidget {
  const JumpBackCard({super.key, required this.onOpenPlaylist});

  final ValueChanged<Playlist> onOpenPlaylist;

  static Playlist? _find(LibraryProvider library, String? id) {
    if (id == null) return null;
    for (final playlist in [
      ...library.userPlaylists,
      ...library.mixedPlaylists,
    ]) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  Future<void> _startPlaylist(BuildContext context, Playlist playlist) async {
    final library = context.read<LibraryProvider>();
    final player = context.read<PlayerProvider>();
    var source = playlist;
    if (source.tracks.isEmpty) {
      if (source.isMixed) {
        onOpenPlaylist(source);
        return;
      }
      try {
        source = await library.loadTracks(source);
      } catch (error) {
        Log.w('home', 'jump back: could not load playlist tracks', error);
        if (context.mounted) onOpenPlaylist(playlist);
        return;
      }
    }
    if (source.tracks.isEmpty) return;
    await player.playQueue(source.tracks, sourcePlaylist: source);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    final state = context.select<PlayerProvider, _PlayerState>(
      (p) => _PlayerState(
        lastPlaylistId: p.lastPlaylistId,
        sourcePlaylistId: p.sourcePlaylistId,
        hasTrack: p.currentTrack != null,
        currentTitle: p.currentTrack?.title,
        isPlaying: p.isPlaying,
        shuffle: p.shuffle,
        repeatMode: p.repeatMode,
      ),
    );
    final playlist = _find(library, state.lastPlaylistId);
    if (playlist == null) return const SizedBox.shrink();

    final player = context.read<PlayerProvider>();
    final isCurrent = state.hasTrack && state.sourcePlaylistId == playlist.id;
    final isPlaying = isCurrent && state.isPlaying;
    final songCount = playlist.tracks.isNotEmpty
        ? playlist.tracks.length
        : playlist.itemCount;
    final subtitle = isCurrent && state.currentTitle != null
        ? state.currentTitle!
        : '$songCount ${songCount == 1 ? 'song' : 'songs'}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: ArtworkTheme(
        imageUrl: artworkColors ? playlist.coverImageUrl : null,
        child: Builder(
          builder: (context) {
            final theme = Theme.of(context);
            final colors = theme.colorScheme;
            final onCard = colors.onPrimaryContainer;
            final cardTheme = theme.copyWith(
              colorScheme: colors.copyWith(
                primary: onCard,
                onPrimary: colors.primaryContainer,
                onSurface: onCard,
                surfaceContainerHigh: onCard.withValues(alpha: 0.14),
              ),
            );
            return GestureDetector(
              onTap: () => onOpenPlaylist(playlist),
              child: TintedHeader(
                padding: const EdgeInsets.all(14),
                borderRadius: BorderRadius.circular(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        NetworkThumbnail(
                          url: playlist.coverImageUrl,
                          width: 68,
                          height: 68,
                          hiResSize: 200,
                          borderRadius: BorderRadius.circular(14),
                          iconSize: 26,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OverlineLabel(
                                isPlaying ? 'Playing from' : 'Jump back in',
                                color: onCard.withValues(alpha: 0.8),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                playlist.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: onCard,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: onCard.withValues(alpha: 0.8),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          tooltip: '',
                          iconSize: 30,
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(52),
                            backgroundColor: onCard,
                            foregroundColor: colors.primaryContainer,
                          ),
                          onPressed: isCurrent
                              ? player.togglePlayPause
                              : () => _startPlaylist(context, playlist),
                          icon: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Theme(
                            data: cardTheme,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                children: [
                                  ShuffleButton(
                                    active: state.shuffle,
                                    onTap: player.toggleShuffle,
                                  ),
                                  const SizedBox(width: 8),
                                  RepeatButton(
                                    mode: state.repeatMode,
                                    onTap: player.cycleRepeatMode,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '',
                          iconSize: 30,
                          onPressed: isCurrent ? player.previous : null,
                          icon: Icon(
                            Icons.skip_previous_rounded,
                            color: isCurrent
                                ? onCard
                                : onCard.withValues(alpha: 0.35),
                          ),
                        ),
                        IconButton(
                          tooltip: '',
                          iconSize: 30,
                          onPressed: isCurrent ? player.next : null,
                          icon: Icon(
                            Icons.skip_next_rounded,
                            color: isCurrent
                                ? onCard
                                : onCard.withValues(alpha: 0.35),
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
  }
}

class _PlayerState {
  const _PlayerState({
    required this.lastPlaylistId,
    required this.sourcePlaylistId,
    required this.hasTrack,
    required this.currentTitle,
    required this.isPlaying,
    required this.shuffle,
    required this.repeatMode,
  });

  final String? lastPlaylistId;
  final String? sourcePlaylistId;
  final bool hasTrack;
  final String? currentTitle;
  final bool isPlaying;
  final bool shuffle;
  final PlayerRepeatMode repeatMode;

  @override
  bool operator ==(Object other) =>
      other is _PlayerState &&
      other.lastPlaylistId == lastPlaylistId &&
      other.sourcePlaylistId == sourcePlaylistId &&
      other.hasTrack == hasTrack &&
      other.currentTitle == currentTitle &&
      other.isPlaying == isPlaying &&
      other.shuffle == shuffle &&
      other.repeatMode == repeatMode;

  @override
  int get hashCode => Object.hash(
    lastPlaylistId,
    sourcePlaylistId,
    hasTrack,
    currentTitle,
    isPlaying,
    shuffle,
    repeatMode,
  );
}
