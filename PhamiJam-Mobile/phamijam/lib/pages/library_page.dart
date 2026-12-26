import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/create_playlist_sheet.dart';
import 'package:phamijam/components/playlist_actions_dialog.dart';
import 'package:phamijam/components/playlist_pin_action.dart';
import 'package:phamijam/components/save_playlist_sheet.dart';
import 'package:phamijam/models/playlist.dart';
import 'package:phamijam/pages/import_spotify_page.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/saved_playlists_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/section_header.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/services/playlist_filter_prefs.dart';
import 'package:phamijam/services/log_service.dart';

class LibraryPage extends StatefulWidget {
  final ValueChanged<Playlist> onOpenPlaylist;

  const LibraryPage({super.key, required this.onOpenPlaylist});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

enum _PlaylistFilter { all, youtube, phamijam, saved }

class _LibraryPageState extends State<LibraryPage> {
  _PlaylistFilter _filter = _PlaylistFilter.all;

  Future<void> _restoreFilter() async {
    final saved = await PlaylistFilterPrefs.load();
    if (saved == null || !mounted) return;
    final match = _PlaylistFilter.values.where((f) => f.name == saved);
    if (match.isNotEmpty) setState(() => _filter = match.first);
  }

  void _selectFilter(_PlaylistFilter value) {
    if (value == _filter) return;
    setState(() => _filter = value);
    Log.i('library', 'playlist filter -> ${value.name}');
    PlaylistFilterPrefs.save(
      value.name,
      isDefault: value == _PlaylistFilter.all,
    );
  }

  Widget _buildFilterChips({
    required int youtube,
    required int phamijam,
    required int saved,
  }) {
    Widget chip(_PlaylistFilter filter, String label, int count) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text('$label · $count'),
        selected: _filter == filter,
        onSelected: (_) => _selectFilter(filter),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(_PlaylistFilter.all, 'All', youtube + phamijam + saved),
          chip(_PlaylistFilter.youtube, 'YouTube', youtube),
          chip(_PlaylistFilter.phamijam, 'PhamiJam', phamijam),
          chip(_PlaylistFilter.saved, 'Saved', saved),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _restoreFilter();
  }

  Future<void> _showPlaylistActions() async {
    final action = await showPlaylistActionsDialog(context);
    if (action == null || !mounted) return;
    Playlist? playlist;
    switch (action) {
      case PlaylistAction.createYoutube:
        playlist = await showCreatePlaylistSheet(context, mixed: false);
      case PlaylistAction.createPhamijam:
        playlist = await showCreatePlaylistSheet(context, mixed: true);
      case PlaylistAction.importYoutube:
        await showSavePlaylistSheet(context);
      case PlaylistAction.importSpotify:
        playlist = await Navigator.of(context).push<Playlist>(
          MaterialPageRoute(builder: (_) => const ImportSpotifyPage()),
        );
    }
    if (playlist != null && mounted) widget.onOpenPlaylist(playlist);
  }

  void _openLocalFiles(BuildContext context, LibraryProvider library) {
    if (!library.hasConnectedDriveFolder) {
      AppFlushbar.info(
        context,
        'Connect Google Drive in Settings to play your songs.',
      );
      return;
    }
    widget.onOpenPlaylist(library.localFilesPlaylist);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final savedPlaylists = context.watch<SavedPlaylistsProvider>();
    final settings = context.watch<SettingsProvider>();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Your Library',
                style: Theme.of(
                  context,
                ).textTheme.headlineMedium?.copyWith(fontSize: 22),
              ),
              _ActionIconButton(
                icon: Icons.playlist_add_rounded,
                onTap: _showPlaylistActions,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: library.isLoading
                ? const PlaylistCardsSkeleton(count: 6, crossAxisCount: 2)
                : library.errorMessage != null &&
                      library.userPlaylists.isEmpty &&
                      library.likedSongs.isEmpty
                ? _ErrorState(
                    message: library.errorMessage!,
                    onRetry: library.needsGoogleReconnect
                        ? library.connectGoogleAccount
                        : library.refresh,
                    retryLabel: library.needsGoogleReconnect
                        ? 'Connect Google Account'
                        : 'Try again',
                  )
                : _buildContent(
                    context,
                    library,
                    savedPlaylists,
                    settings,
                  ).appear(context),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    LibraryProvider library,
    SavedPlaylistsProvider savedPlaylists,
    SettingsProvider settings,
  ) {
    if (library.userPlaylists.isEmpty &&
        library.likedSongs.isEmpty &&
        library.localFiles.isEmpty &&
        library.mixedPlaylists.isEmpty &&
        savedPlaylists.playlists.isEmpty) {
      return _EmptyState(onRefresh: library.refresh);
    }
    final playlists = library.userPlaylists
        .where((p) => !settings.isPlaylistHidden(p.id))
        .toList();
    final saved = savedPlaylists.playlists;
    final showMain =
        _filter == _PlaylistFilter.all || _filter == _PlaylistFilter.youtube;
    final showMixed =
        _filter == _PlaylistFilter.all || _filter == _PlaylistFilter.phamijam;
    final showSaved =
        _filter == _PlaylistFilter.all || _filter == _PlaylistFilter.saved;

    return RefreshIndicator(
      onRefresh: () =>
          Future.wait([library.refresh(), savedPlaylists.refresh()]),
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _buildFilterChips(
                youtube: playlists.length,
                phamijam: library.mixedPlaylists.length,
                saved: saved.length,
              ),
            ),
          ),
          if (showMain)
            SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.82,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                if (index == 0) {
                  return _LikedSongsCard(
                    count: library.likedSongs.length,
                    onTap: () =>
                        widget.onOpenPlaylist(library.likedSongsPlaylist),
                  );
                }
                if (index == 1) {
                  return _LocalFilesCard(
                    count: library.localFiles.length,
                    onTap: () => _openLocalFiles(context, library),
                  );
                }
                final playlist = playlists[index - 2];
                return _LibraryPlaylistTile(
                  playlist: playlist,
                  onTap: () => widget.onOpenPlaylist(playlist),
                  onLongPress: () => togglePlaylistPin(context, playlist),
                  onTogglePin: () => togglePlaylistPin(context, playlist),
                );
              }, childCount: playlists.length + 2),
            ),
          if (_filter == _PlaylistFilter.phamijam &&
              library.mixedPlaylists.isEmpty)
            const _FilterEmptyMessage(
              'No PhamiJam playlists yet. Add songs to one from the song menu.',
            ),
          if (_filter == _PlaylistFilter.saved && saved.isEmpty)
            const _FilterEmptyMessage('No saved playlists yet.'),
          if (showMixed && library.mixedPlaylists.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: SectionHeader(title: 'PhamiJam Playlists'),
              ),
            ),
            SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.82,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final playlist = library.mixedPlaylists[index];
                return _LibraryPlaylistTile(
                  playlist: playlist,
                  onTap: () => widget.onOpenPlaylist(playlist),
                  onLongPress: () => togglePlaylistPin(context, playlist),
                  onTogglePin: () => togglePlaylistPin(context, playlist),
                );
              }, childCount: library.mixedPlaylists.length),
            ),
          ],
          if (showSaved && saved.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: SectionHeader(title: 'Saved Playlists'),
              ),
            ),
            SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 0.82,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final playlist = saved[index];
                return _LibraryPlaylistTile(
                  playlist: playlist,
                  onTap: () => widget.onOpenPlaylist(playlist),
                  onLongPress: () => savedPlaylists.unsave(playlist.id),
                  onTogglePin: null,
                  onUnsave: () => savedPlaylists.unsave(playlist.id),
                  onShare: () =>
                      ShareLinkService.sharePlaylist(context, playlist),
                );
              }, childCount: saved.length),
            ),
          ],
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: 24 + MediaQuery.paddingOf(context).bottom,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterEmptyMessage extends StatelessWidget {
  final String message;

  const _FilterEmptyMessage(this.message);

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

class _LibraryPlaylistTile extends StatelessWidget {
  final Playlist playlist;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onTogglePin;
  final VoidCallback? onUnsave;
  final VoidCallback? onShare;

  const _LibraryPlaylistTile({
    required this.playlist,
    required this.onTap,
    this.onLongPress,
    this.onTogglePin,
    this.onUnsave,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: NetworkThumbnail(
                        url: playlist.coverImageUrl,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        borderRadius: BorderRadius.circular(8),
                        iconSize: 32,
                      ),
                    ),
                    if (playlist.isPinned)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: colorScheme.shadow.withValues(
                                  alpha: 0.45,
                                ),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.push_pin_rounded,
                            color: colorScheme.onPrimary,
                            size: 14,
                          ),
                        ),
                      ),
                    if (onTogglePin != null ||
                        onUnsave != null ||
                        onShare != null)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.45),
                          shape: const CircleBorder(),
                          child: PopupMenuButton<String>(
                            tooltip: '',
                            splashRadius: 16,
                            borderRadius: BorderRadius.circular(16),
                            onSelected: (value) {
                              if (value == 'toggle_pin') onTogglePin?.call();
                              if (value == 'unsave') onUnsave?.call();
                              if (value == 'share') onShare?.call();
                            },
                            itemBuilder: (context) => [
                              if (onShare != null)
                                const AppMenuItem(
                                  value: 'share',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.share_rounded),
                                    title: Text('Share playlist'),
                                  ),
                                ),
                              if (onUnsave != null)
                                const AppMenuItem(
                                  value: 'unsave',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      Icons.bookmark_remove_outlined,
                                    ),
                                    title: Text('Remove from saved'),
                                  ),
                                ),
                              if (onTogglePin != null)
                                AppMenuItem(
                                  value: 'toggle_pin',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      playlist.isPinned
                                          ? Icons.push_pin_outlined
                                          : Icons.push_pin_rounded,
                                    ),
                                    title: Text(
                                      playlist.isPinned
                                          ? 'Unpin playlist'
                                          : 'Pin playlist',
                                    ),
                                  ),
                                ),
                            ],
                            child: const Padding(
                              padding: EdgeInsets.all(7),
                              child: Icon(
                                Icons.more_vert_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                playlist.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '${playlist.itemCount} ${playlist.isMixed ? 'songs' : 'videos'}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LikedSongsCard extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _LikedSongsCard({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [colorScheme.primary, colorScheme.surfaceContainer],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Center(
                  child: Icon(
                    Icons.favorite_rounded,
                    color: colorScheme.onPrimary,
                    size: 40,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Liked Songs',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '$count songs',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocalFilesCard extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _LocalFilesCard({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Center(
                  child: Icon(
                    Icons.folder_rounded,
                    color: colorScheme.onSurface,
                    size: 40,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Google Drive',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '$count songs',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final Future<void> Function() onRefresh;

  const _EmptyState({required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.library_music_rounded,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'Your library is empty',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Like a song or create a playlist on YouTube to see it here.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRefresh, child: const Text('Refresh')),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;
  final String retryLabel;

  const _ErrorState({
    required this.message,
    required this.onRetry,
    this.retryLabel = 'Try again',
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ActionIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHigh,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 20, color: colorScheme.onSurface),
        ),
      ),
    );
  }
}
