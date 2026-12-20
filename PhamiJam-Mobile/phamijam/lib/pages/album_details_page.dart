import 'package:flutter/material.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/components/add_to_playlist_sheet.dart';
import 'package:phamijam/components/download_action.dart';
import 'package:phamijam/components/like_action.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/pages/artist_page.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/widgets/mini_player.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/play_button.dart';
import 'package:phamijam/widgets/swipe_back.dart';
import 'package:phamijam/widgets/track_tile.dart';
import 'package:provider/provider.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/page_design.dart';

class _AlbumSnapshot {
  const _AlbumSnapshot({
    required this.album,
    required this.tracks,
    required this.totalPlays,
    required this.moreByArtist,
    required this.yourSongPlays,
    required this.loadedAt,
  });

  final Map<String, dynamic> album;
  final List<Track> tracks;
  final int totalPlays;
  final List<Map<String, dynamic>> moreByArtist;
  final Map<String, int> yourSongPlays;
  final DateTime loadedAt;
}

class AlbumDetailsPage extends StatefulWidget {
  final String albumId;
  final String albumTitle;
  final String artistId;
  final String artistName;

  const AlbumDetailsPage({
    super.key,
    required this.albumId,
    required this.albumTitle,
    required this.artistId,
    required this.artistName,
  });

  @override
  State<AlbumDetailsPage> createState() => _AlbumDetailsPageState();
}

class _AlbumDetailsPageState extends State<AlbumDetailsPage> {
  Map<String, dynamic>? _album;
  List<Track> _tracks = const [];
  int _totalPlays = 0;
  bool _loading = true;
  String? _error;
  bool _selectionMode = false;
  final Set<String> _selectedTrackIds = {};
  bool _showFullDescription = false;
  Map<String, int> _yourSongPlays = const {};
  List<Map<String, dynamic>> _moreByArtist = const [];

  void _enterSelectionMode(Track track) {
    setState(() {
      _selectionMode = true;
      _selectedTrackIds
        ..clear()
        ..add(track.id);
    });
  }

  void _toggleTrackSelection(Track track) {
    setState(() {
      if (!_selectedTrackIds.remove(track.id)) {
        _selectedTrackIds.add(track.id);
      }
      if (_selectedTrackIds.isEmpty) _selectionMode = false;
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedTrackIds.clear();
    });
  }

  Future<void> _addSelectedToPlaylist() async {
    final selectedTracks = _tracks
        .where((t) => _selectedTrackIds.contains(t.id))
        .toList();
    if (selectedTracks.isEmpty) return;
    await showAddTracksToPlaylistSheet(context, selectedTracks);
    if (!mounted) return;
    _exitSelectionMode();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<Map<String, dynamic>>> _loadMoreByArtist(YTMusic ytmusic) async {
    if (widget.artistId.isEmpty) return const [];
    var items = cachedArtistReleases(widget.artistId);
    if (items == null) {
      try {
        final artist = Map<String, dynamic>.from(
          await ytmusic
              .getArtist(widget.artistId)
              .timeout(const Duration(seconds: 4)),
        );
        List<Map<String, dynamic>> results(dynamic section) {
          final list = section is Map ? section['results'] : null;
          if (list is! List) return const [];
          return list
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
        }

        items = [...results(artist['albums']), ...results(artist['singles'])];
      } catch (error) {
        Log.w('browse', 'loading more albums by artist failed', error);
        return const [];
      }
    }
    return items
        .where((item) => readYtString(item['browseId']) != widget.albumId)
        .toList();
  }

  void _openOtherAlbum(Map<String, dynamic> item) {
    final browseId = readYtString(item['browseId']);
    if (browseId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtworkScope(
          child: AlbumDetailsPage(
            albumId: browseId,
            albumTitle: readYtString(item['title'], 'Album'),
            artistId: widget.artistId,
            artistName: widget.artistName,
          ),
        ),
      ),
    );
  }

  void _downloadAll() {
    final missing = _tracks
        .where((t) => (t.videoId ?? '').isNotEmpty)
        .where(
          (t) => !context.read<DownloadsProvider>().isDownloaded(t.videoId),
        )
        .toList();
    if (missing.isEmpty) {
      AppFlushbar.info(context, 'Every song here is already downloaded.');
      return;
    }
    context.read<DownloadsProvider>().downloadPlaylist(missing);
    AppFlushbar.success(
      context,
      'Downloading ${missing.length} '
      '${missing.length == 1 ? 'song' : 'songs'}',
    );
  }

  String _durationLabel() {
    final total = _tracks.fold<Duration>(
      Duration.zero,
      (sum, t) => sum + t.duration,
    );
    if (total == Duration.zero) return '';
    final minutes = (total.inSeconds / 60).round();
    return minutes >= 60
        ? '${minutes ~/ 60} h ${minutes % 60} min'
        : '$minutes min';
  }

  static final Map<String, _AlbumSnapshot> _cache = {};
  static const Duration _cacheAge = Duration(minutes: 10);
  static const int _cacheSize = 30;

  void _apply(_AlbumSnapshot snapshot) {
    _album = snapshot.album;
    _tracks = snapshot.tracks;
    _totalPlays = snapshot.totalPlays;
    _moreByArtist = snapshot.moreByArtist;
    _yourSongPlays = snapshot.yourSongPlays;
    _loading = false;
    _error = null;
  }

  Future<(Map<String, dynamic>, List<Track>)> _loadAlbum(
    YTMusic ytmusic,
  ) async {
    final album = Map<String, dynamic>.from(
      await ytmusic.getAlbum(widget.albumId),
    );
    final albumThumbnail = ytThumbnailUrl(album);
    final tracks = (album['tracks'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => readYtString(item['videoId']).isNotEmpty)
        .map(
          (item) => ytSongToTrack(
            item,
            fallbackArtistName: widget.artistName,
            fallbackArtistId: widget.artistId,
            fallbackThumbnailUrl: albumThumbnail,
          ),
        )
        .toList();
    return (album, await withPlayCounts(tracks, sort: false));
  }

  Future<void> _load() async {
    final cached = _cache[widget.albumId];
    if (cached != null &&
        DateTime.now().difference(cached.loadedAt) < _cacheAge) {
      setState(() => _apply(cached));
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final ytmusic = await YTMusic.create();
      final (albumAndTracks, moreByArtist, yourSongPlays) = await (
        _loadAlbum(ytmusic),
        _loadMoreByArtist(ytmusic),
        ListeningStats.songPlaysThisYear().catchError(
          (Object _) => const <String, int>{},
        ),
      ).wait;
      final (album, tracks) = albumAndTracks;
      final snapshot = _AlbumSnapshot(
        album: album,
        tracks: tracks,
        totalPlays: tracks.fold<int>(0, (sum, t) => sum + (t.viewCount ?? 0)),
        moreByArtist: moreByArtist,
        yourSongPlays: yourSongPlays,
        loadedAt: DateTime.now(),
      );
      _cache.remove(widget.albumId);
      _cache[widget.albumId] = snapshot;
      while (_cache.length > _cacheSize) {
        _cache.remove(_cache.keys.first);
      }
      if (!mounted) return;
      setState(() => _apply(snapshot));
    } catch (error) {
      Log.e('browse', 'load failed', error);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Couldn't load this album.";
      });
    }
  }

  List<MapEntry<String, String?>> _artistLinks(Map<String, dynamic>? album) {
    final entries = <MapEntry<String, String?>>[];
    final artists = album?['artists'];
    if (artists is List) {
      for (final artist in artists) {
        if (artist is Map) {
          final name = cleanArtistName(readYtString(artist['name']));
          if (name.isNotEmpty) {
            final id = readYtString(artist['id']);
            entries.add(MapEntry(name, id.isEmpty ? null : id));
          }
        }
      }
    }
    if (entries.isEmpty) {
      entries.add(
        MapEntry(cleanArtistName(widget.artistName), widget.artistId),
      );
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerProvider>();
    final isPlaying = context.select<PlayerProvider, bool>((p) => p.isPlaying);
    final currentTrackId = context.select<PlayerProvider, String?>(
      (p) => p.currentTrack?.id,
    );
    final isShuffled = context.select<PlayerProvider, bool>((p) => p.shuffle);
    final repeatMode = context.select<PlayerProvider, PlayerRepeatMode>(
      (p) => p.repeatMode,
    );
    final library = context.watch<LibraryProvider>();
    final downloads = context.watch<DownloadsProvider>();
    final colorScheme = Theme.of(context).colorScheme;
    final album = _album;
    final displayTitle = album != null
        ? readYtString(album['title'], widget.albumTitle)
        : widget.albumTitle;
    final thumbnailUrl = album != null ? ytThumbnailUrl(album) : '';
    final year = album != null ? readYtString(album['year']) : '';
    final description = album != null ? readYtString(album['description']) : '';
    final artistLinks = _artistLinks(album);
    final isThisAlbumPlaying =
        isPlaying &&
        currentTrackId != null &&
        _tracks.any((t) => t.id == currentTrackId);

    final type = album != null ? readYtString(album['type'], 'Album') : 'Album';
    final duration = _durationLabel();
    final facts = [
      type,
      if (year.isNotEmpty) year,
      if (_tracks.isNotEmpty)
        '${_tracks.length} ${_tracks.length == 1 ? 'song' : 'songs'}',
      if (duration.isNotEmpty) duration,
      if (_totalPlays > 0) '${formatPlayCount(_totalPlays)} plays',
    ].join(' · ');
    final yourPlays = _tracks.fold<int>(
      0,
      (sum, t) => sum + (_yourSongPlays[t.videoId] ?? 0),
    );
    final onHeader = colorScheme.onPrimaryContainer;
    ArtworkScope.setImageUrl(context, thumbnailUrl);

    final topBar = Row(
      children: _selectionMode
          ? [
              IconButton(
                onPressed: _exitSelectionMode,
                icon: Icon(Icons.close_rounded, color: onHeader),
              ),
              Expanded(
                child: Text(
                  '${_selectedTrackIds.length} selected',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(color: onHeader),
                ),
              ),
              IconButton(
                onPressed: _selectedTrackIds.isEmpty
                    ? null
                    : _addSelectedToPlaylist,
                icon: Icon(Icons.playlist_add_rounded, color: onHeader),
              ),
            ]
          : const [HeaderBackButton()],
    );

    return SwipeBack(
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        extendBody: true,
        bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TintedHeader(
                padding: EdgeInsets.fromLTRB(
                  12,
                  MediaQuery.paddingOf(context).top + 4,
                  12,
                  22,
                ),
                child: Column(
                  children: [
                    topBar,
                    const SizedBox(height: 4),
                    Container(
                      width: 196,
                      height: 196,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 36,
                            offset: const Offset(0, 16),
                          ),
                        ],
                      ),
                      child: NetworkThumbnail(
                        url: thumbnailUrl,
                        width: 196,
                        height: 196,
                        hiResSize: 400,
                        borderRadius: BorderRadius.circular(14),
                        iconSize: 48,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      displayTitle,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onHeader,
                        fontSize: 26,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final entry in artistLinks)
                          GestureDetector(
                            onTap: entry.value == null
                                ? null
                                : openArtistPageCallback(
                                    context,
                                    channelId: entry.value,
                                    artistName: entry.key,
                                  ),
                            child: Text(
                              entry.key,
                              style: TextStyle(
                                color: onHeader,
                                fontWeight: FontWeight.w700,
                                decoration: entry.value == null
                                    ? null
                                    : TextDecoration.underline,
                                decorationColor: onHeader,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (facts.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        facts,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: onHeader.withValues(alpha: 0.85),
                          fontSize: 13,
                        ),
                      ),
                    ],
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: () => setState(
                          () => _showFullDescription = !_showFullDescription,
                        ),
                        child: Text(
                          description,
                          textAlign: TextAlign.center,
                          maxLines: _showFullDescription ? null : 3,
                          overflow: _showFullDescription
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: TextStyle(
                            color: onHeader.withValues(alpha: 0.8),
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: '',
                          onPressed: _tracks.isEmpty ? null : _downloadAll,
                          icon: Icon(
                            Icons.download_for_offline_outlined,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 4),
                        ShuffleButton(
                          active: isShuffled,
                          onTap: _tracks.isEmpty ? null : player.toggleShuffle,
                        ),
                        const SizedBox(width: 8),
                        RepeatButton(
                          mode: repeatMode,
                          onTap: player.cycleRepeatMode,
                        ),
                        const Spacer(),
                        PlayButton(
                          isPlaying: isThisAlbumPlaying,
                          onTap: _tracks.isEmpty
                              ? null
                              : () => isThisAlbumPlaying
                                    ? player.togglePlayPause()
                                    : isShuffled
                                    ? player.shufflePlay(_tracks)
                                    : player.playQueue(_tracks),
                        ),
                      ],
                    ),
                    if (yourPlays > 0) ...[
                      const SizedBox(height: 10),
                      YourPlaysChip(
                        plays: Future.value(yourPlays),
                        label: (n) =>
                            "You've played songs from here $n "
                            "${n == 1 ? 'time' : 'times'} this year ✨",
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (_loading)
                      const TrackListSkeleton()
                    else if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: _load,
                                child: const Text('Try again'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else if (_tracks.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: Text(
                            'No playable tracks were found for this album.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else
                      ...List.generate(_tracks.length, (i) {
                        final track = _tracks[i];
                        return TrackTile(
                          index: i + 1,
                          track: track,
                          showPlays: true,
                          isActive: currentTrackId == track.id,
                          selectionMode: _selectionMode,
                          selected: _selectedTrackIds.contains(track.id),
                          onTap: _selectionMode
                              ? () => _toggleTrackSelection(track)
                              : () => player.playQueue(_tracks, startIndex: i),
                          onLongPress: _selectionMode
                              ? () => _toggleTrackSelection(track)
                              : () => _enterSelectionMode(track),
                          onPlayNext: () => player.playNext(track),
                          onAddToQueue: () => player.addToQueue(track),
                          onMore: () =>
                              _selectionMode && _selectedTrackIds.isNotEmpty
                              ? _addSelectedToPlaylist()
                              : showAddToPlaylistSheet(context, track),
                          isLiked: library.isLiked(track),
                          onToggleLike: () => toggleTrackLike(context, track),
                          isDownloaded: downloads.isDownloaded(track.videoId),
                          downloadProgress: downloads.progressFor(
                            track.videoId,
                          ),
                          onToggleDownload: () =>
                              toggleTrackDownload(context, track),
                          onCancelDownload: track.videoId == null
                              ? null
                              : () => downloads.cancelDownload(track.videoId!),
                        );
                      }),
                    if (_moreByArtist.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text(
                        'More by ${cleanArtistName(widget.artistName)}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 196,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _moreByArtist.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final item = _moreByArtist[index];
                            return CoverCard(
                              imageUrl: ytThumbnailUrl(item),
                              title: readYtString(item['title'], 'Album'),
                              subtitle: readYtString(item['year']),
                              onTap: () => _openOtherAlbum(item),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const FloatingPlayerSpacer(),
            ],
          ),
        ),
      ),
    );
  }
}
