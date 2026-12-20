import 'package:flutter/material.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/components/add_to_playlist_sheet.dart';
import 'package:phamijam/components/download_action.dart';
import 'package:phamijam/components/like_action.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/pages/album_details_page.dart';
import 'package:phamijam/pages/youtube_channel_page.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/youtube_service.dart';
import 'package:phamijam/widgets/mini_player.dart';
import 'package:phamijam/widgets/swipe_back.dart';
import 'package:phamijam/widgets/track_tile.dart';
import 'package:provider/provider.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:phamijam/widgets/play_button.dart';

VoidCallback? openArtistPageCallback(
  BuildContext context, {
  required String? channelId,
  required String artistName,
}) {
  if (channelId == null || channelId.isEmpty) return null;
  return () {
    final engine = context.read<SettingsProvider>().searchEngine;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtworkScope(
          child: engine == SearchEngine.youtube
              ? YoutubeChannelPage(
                  channelId: channelId,
                  channelName: artistName,
                )
              : ArtistPage(channelId: channelId, artistName: artistName),
        ),
      ),
    );
  };
}

String readYtString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  final text = value.toString().trim();
  return text.isEmpty ? fallback : text;
}

String ytThumbnailUrl(Map<String, dynamic> item) {
  final direct = readYtString(item['thumbnailUrl']);
  if (direct.isNotEmpty) return direct;

  final thumbnails = item['thumbnails'];
  if (thumbnails is List) {
    var bestUrl = '';
    var bestArea = -1;
    for (final thumbnail in thumbnails) {
      if (thumbnail is! Map) continue;
      final url = readYtString(thumbnail['url']);
      if (url.isEmpty) continue;
      final width = (thumbnail['width'] as num?)?.toInt() ?? 0;
      final height = (thumbnail['height'] as num?)?.toInt() ?? 0;
      final area = width * height;
      if (area >= bestArea) {
        bestArea = area;
        bestUrl = url;
      }
    }
    if (bestUrl.isNotEmpty) return bestUrl;
  }
  return '';
}

String _labelCount(String value, String label) {
  if (value.isEmpty) return value;
  if (value.toLowerCase().contains(label)) return value;
  return '$value $label';
}

Duration ytSongDuration(Map<String, dynamic> item) {
  final seconds = item['duration_seconds'] ?? item['durationSeconds'];
  if (seconds is int) return Duration(seconds: seconds);
  final raw = item['duration'];
  if (raw is String && raw.contains(':')) {
    var total = 0;
    for (final part in raw.split(':')) {
      total = total * 60 + (int.tryParse(part) ?? 0);
    }
    return Duration(seconds: total);
  }
  return Duration.zero;
}

Track ytSongToTrack(
  Map<String, dynamic> item, {
  required String fallbackArtistName,
  required String fallbackArtistId,
  String? fallbackThumbnailUrl,
}) {
  final videoId = readYtString(item['videoId']);
  final artists = item['artists'];
  var artistName = fallbackArtistName;
  String? artistId;
  if (artists is List && artists.isNotEmpty) {
    final first = artists.first;
    if (first is Map) {
      final name = cleanArtistName(readYtString(first['name']));
      if (name.isNotEmpty) artistName = name;
      final id = readYtString(first['id']);
      if (id.isNotEmpty) artistId = id;
    }
  }
  var thumbnailUrl = ytThumbnailUrl(item);
  if (thumbnailUrl.isEmpty) thumbnailUrl = fallbackThumbnailUrl ?? '';

  return Track(
    id: videoId.isEmpty ? item.hashCode.toString() : 'yt-$videoId',
    title: readYtString(item['title'], 'Unknown song'),
    artist: cleanArtistName(artistName),
    thumbnailUrl: thumbnailUrl,
    duration: ytSongDuration(item),
    videoId: videoId.isEmpty ? null : videoId,
    channelId: artistId ?? fallbackArtistId,
  );
}

Future<List<Track>> withPlayCounts(
  List<Track> tracks, {
  bool sort = true,
}) async {
  try {
    final ids = tracks.map((t) => t.videoId).whereType<String>().toSet();
    if (ids.isEmpty) return tracks;
    final stats = await YoutubeService.fetchVideoStats(
      ids.toList(),
    ).timeout(const Duration(seconds: 8));
    final enriched = [
      for (final t in tracks)
        t.withStats(
          viewCount: (stats[t.videoId]?.viewCount ?? 0) > 0
              ? stats[t.videoId]!.viewCount
              : null,
          duration: t.duration == Duration.zero
              ? stats[t.videoId]?.duration
              : null,
        ),
    ];
    if (sort) {
      final order = {for (var i = 0; i < enriched.length; i++) enriched[i]: i};
      enriched.sort((a, b) {
        final byPlays = (b.viewCount ?? -1).compareTo(a.viewCount ?? -1);
        return byPlays != 0 ? byPlays : order[a]!.compareTo(order[b]!);
      });
    }
    return enriched;
  } catch (error) {
    Log.w('browse', 'loading play counts failed', error);
    return tracks;
  }
}

List<Map<String, dynamic>>? cachedArtistReleases(String channelId) {
  final snapshot = _ArtistPageState._cache[channelId];
  if (snapshot == null ||
      DateTime.now().difference(snapshot.loadedAt) >=
          _ArtistPageState._cacheAge) {
    return null;
  }
  return [...snapshot.albums, ...snapshot.singles];
}

class _ArtistSnapshot {
  const _ArtistSnapshot({
    required this.artist,
    required this.songs,
    required this.albums,
    required this.singles,
    required this.loadedAt,
  });

  final Map<String, dynamic> artist;
  final List<Track> songs;
  final List<Map<String, dynamic>> albums;
  final List<Map<String, dynamic>> singles;
  final DateTime loadedAt;
}

class ArtistPage extends StatefulWidget {
  final String channelId;
  final String artistName;

  const ArtistPage({
    super.key,
    required this.channelId,
    required this.artistName,
  });

  @override
  State<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends State<ArtistPage> {
  static const int displaySongsLimit = 5;

  Map<String, dynamic>? _artist;
  List<Track> _songs = const [];
  List<Map<String, dynamic>> _albums = const [];
  List<Map<String, dynamic>> _singles = const [];
  bool _loading = true;
  String? _error;
  bool _showAllSongs = false;
  bool _showFullBio = false;
  late final Future<int> _yourPlays = ListeningStats.artistPlaysThisYear(
    artistName: widget.artistName,
    channelId: widget.channelId,
  ).catchError((Object _) => 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static final Map<String, _ArtistSnapshot> _cache = {};
  static const Duration _cacheAge = Duration(minutes: 10);
  static const int _cacheSize = 20;

  void _apply(_ArtistSnapshot snapshot) {
    _artist = snapshot.artist;
    _songs = snapshot.songs;
    _albums = snapshot.albums;
    _singles = snapshot.singles;
    _loading = false;
    _error = null;
  }

  List<Track> _toTracks(
    List<Map<String, dynamic>> items,
    Map<String, dynamic> artist,
  ) {
    final artistThumbnail = ytThumbnailUrl(artist);
    final seen = <String>{};
    return [
      for (final item in items)
        if (readYtString(item['videoId']).isNotEmpty &&
            seen.add(readYtString(item['videoId'])))
          ytSongToTrack(
            item,
            fallbackArtistName: widget.artistName,
            fallbackArtistId: widget.channelId,
            fallbackThumbnailUrl: artistThumbnail,
          ),
    ];
  }

  Future<List<Map<String, dynamic>>> _loadReleases(
    YTMusic ytmusic,
    dynamic section,
  ) async {
    if (section is! Map) return const [];
    final shown = _asMapList(section['results']);
    final browseId = readYtString(section['browseId']);
    final params = readYtString(section['params']);
    if (browseId.isEmpty || params.isEmpty) return shown;
    try {
      final results = await ytmusic.getArtistAlbums(
        browseId,
        params,
        limit: 12,
      );
      final all = results
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      return all.isEmpty ? shown : all;
    } catch (error) {
      Log.w('browse', 'loading the full release list failed', error);
      return shown;
    }
  }

  Future<List<Map<String, dynamic>>> _loadMoreSongs(
    YTMusic ytmusic,
    dynamic section,
  ) async {
    final browseId = section is Map ? readYtString(section['browseId']) : '';
    if (browseId.isEmpty) return const [];
    try {
      final playlist = Map<String, dynamic>.from(
        await ytmusic.getPlaylist(browseId, limit: 50),
      );
      return _asMapList(playlist['tracks']);
    } catch (error) {
      Log.w('browse', 'loading the full song list failed', error);
      return const [];
    }
  }

  Future<dynamic> _songsSection(
    YTMusic ytmusic,
    Map<String, dynamic> artist,
  ) async {
    final section = artist['songs'];
    final hasSongs =
        section is Map &&
        (_asMapList(section['results']).isNotEmpty ||
            readYtString(section['browseId']).isNotEmpty);
    final mainId = readYtString(artist['channelId']);
    if (hasSongs || mainId.isEmpty || mainId == widget.channelId) {
      return section;
    }
    try {
      final main = Map<String, dynamic>.from(await ytmusic.getArtist(mainId));
      Log.i('browse', 'artist ${widget.channelId}: songs taken from $mainId');
      return main['songs'];
    } catch (error) {
      Log.w('browse', 'loading songs from the main channel failed', error);
      return section;
    }
  }

  Future<void> _load() async {
    final cached = _cache[widget.channelId];
    if (cached != null &&
        DateTime.now().difference(cached.loadedAt) < _cacheAge) {
      setState(() => _apply(cached));
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final Map<String, dynamic> artist;
    final YTMusic ytmusic;
    try {
      ytmusic = await YTMusic.create();
      artist = Map<String, dynamic>.from(
        await ytmusic.getArtist(widget.channelId),
      );
    } catch (error) {
      Log.e('browse', 'load failed', error);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Couldn't load this artist.";
      });
      return;
    }

    Future<List<Track>> loadSongs() async {
      final songsSection = await _songsSection(ytmusic, artist);
      final topSongs = _asMapList(
        songsSection is Map ? songsSection['results'] : null,
      );
      final moreSongs = await _loadMoreSongs(ytmusic, songsSection);
      Log.i(
        'browse',
        'artist ${widget.channelId}: ${topSongs.length} top songs, '
            '${moreSongs.length} from the full list',
      );
      return withPlayCounts(_toTracks([...topSongs, ...moreSongs], artist));
    }

    final (songs, albums, singles) = await (
      loadSongs(),
      _loadReleases(ytmusic, artist['albums']),
      _loadReleases(ytmusic, artist['singles']),
    ).wait;

    final snapshot = _ArtistSnapshot(
      artist: artist,
      songs: songs,
      albums: albums,
      singles: singles,
      loadedAt: DateTime.now(),
    );
    _cache.remove(widget.channelId);
    _cache[widget.channelId] = snapshot;
    while (_cache.length > _cacheSize) {
      _cache.remove(_cache.keys.first);
    }
    if (!mounted) return;
    setState(() => _apply(snapshot));
  }

  void _openAlbum(Map<String, dynamic> album) {
    final browseId = readYtString(album['browseId']);
    if (browseId.isEmpty) return;
    final title = readYtString(album['title'], 'Album');
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtworkScope(
          child: AlbumDetailsPage(
            albumId: browseId,
            albumTitle: title,
            artistId: widget.channelId,
            artistName: widget.artistName,
          ),
        ),
      ),
    );
  }

  Widget _buildReleaseShelf(String title, List<Map<String, dynamic>> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(title),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              final year = readYtString(item['year']);
              final type = readYtString(item['type']);
              return CoverCard(
                imageUrl: ytThumbnailUrl(item),
                title: readYtString(item['title'], 'Album'),
                subtitle: [
                  if (year.isNotEmpty) year,
                  if (type.isNotEmpty) type,
                ].join(' · '),
                onTap: () => _openAlbum(item),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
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
    final artist = _artist;
    final displayName = artist != null
        ? cleanArtistName(readYtString(artist['name'], widget.artistName))
        : cleanArtistName(widget.artistName);
    final subscribers = artist != null
        ? _labelCount(readYtString(artist['subscribers']), 'subscribers')
        : '';
    final views = artist != null
        ? _labelCount(readYtString(artist['views']), 'views')
        : '';
    final description = artist != null
        ? readYtString(artist['description'])
        : '';
    final thumbnailUrl = artist != null ? ytThumbnailUrl(artist) : '';
    final hasReleases =
        _songs.isNotEmpty || _albums.isNotEmpty || _singles.isNotEmpty;
    final isThisArtistPlaying =
        isPlaying &&
        currentTrackId != null &&
        _songs.any((t) => t.id == currentTrackId);

    ArtworkScope.setImageUrl(context, thumbnailUrl);
    final visibleSongs = _showAllSongs || _songs.length <= displaySongsLimit
        ? _songs.length
        : displaySongsLimit;

    return SwipeBack(
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        extendBody: true,
        bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfileHero(
                imageUrl: thumbnailUrl,
                overline: 'Artist',
                title: displayName,
                subtitle: [
                  if (subscribers.isNotEmpty) subscribers,
                  if (views.isNotEmpty) views,
                ].join(' · '),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_loading && _error == null && _songs.isNotEmpty) ...[
                      Row(
                        children: [
                          PlayButton(
                            isPlaying: isThisArtistPlaying,
                            onTap: () => isThisArtistPlaying
                                ? player.togglePlayPause()
                                : isShuffled
                                ? player.shufflePlay(_songs)
                                : player.playQueue(_songs),
                          ),
                          const SizedBox(width: 14),
                          ShuffleButton(
                            active: isShuffled,
                            onTap: player.toggleShuffle,
                          ),
                          const SizedBox(width: 8),
                          RepeatButton(
                            mode: repeatMode,
                            onTap: player.cycleRepeatMode,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      YourPlaysChip(
                        plays: _yourPlays,
                        label: (n) =>
                            "You've played $displayName $n "
                            "${n == 1 ? 'time' : 'times'} this year ✨",
                      ),
                      const SizedBox(height: 14),
                      Consumer<SettingsProvider>(
                        builder: (context, settings, _) {
                          return SegmentedButton<SearchEngine>(
                            segments: const [
                              ButtonSegment(
                                value: SearchEngine.youtubeMusic,
                                label: Text('YouTube Music'),
                                icon: Icon(Icons.music_note_rounded),
                              ),
                              ButtonSegment(
                                value: SearchEngine.youtube,
                                label: Text('YouTube'),
                                icon: Icon(Icons.smart_display_rounded),
                              ),
                            ],
                            selected: {settings.searchEngine},
                            showSelectedIcon: false,
                            style: SegmentedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: colorScheme.surfaceContainer,
                              foregroundColor: colorScheme.onSurfaceVariant,
                              selectedBackgroundColor: colorScheme.primary,
                              selectedForegroundColor: colorScheme.onPrimary,
                            ),
                            onSelectionChanged: (selection) {
                              final engine = selection.first;
                              settings.setSearchEngine(engine);
                              if (engine == SearchEngine.youtube) {
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute(
                                    builder: (_) => ArtworkScope(
                                      child: YoutubeChannelPage(
                                        channelId: widget.channelId,
                                        channelName: widget.artistName,
                                      ),
                                    ),
                                  ),
                                );
                              }
                            },
                          );
                        },
                      ),
                    ],
                    if (_loading)
                      const TrackListSkeleton(count: 6)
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
                    else if (!hasReleases)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: Text(
                            'No music found for this artist.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else ...[
                      if (_songs.isNotEmpty) ...[
                        _buildSectionTitle('Popular'),
                        ...List.generate(visibleSongs, (i) {
                          final track = _songs[i];
                          return TrackTile(
                            index: i + 1,
                            track: track,
                            showPlays: true,
                            isActive: currentTrackId == track.id,
                            onTap: () =>
                                player.playQueue(_songs, startIndex: i),
                            onPlayNext: () => player.playNext(track),
                            onAddToQueue: () => player.addToQueue(track),
                            onMore: () =>
                                showAddToPlaylistSheet(context, track),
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
                                : () =>
                                      downloads.cancelDownload(track.videoId!),
                          );
                        }),
                        if (_songs.length > displaySongsLimit)
                          TextButton(
                            onPressed: () =>
                                setState(() => _showAllSongs = !_showAllSongs),
                            child: Text(
                              _showAllSongs ? 'Show less' : 'Show all',
                            ),
                          ),
                      ],
                      if (_albums.isNotEmpty)
                        _buildReleaseShelf('Albums', _albums),
                      if (_singles.isNotEmpty)
                        _buildReleaseShelf('Singles & EPs', _singles),
                    ],
                    if (description.isNotEmpty) ...[
                      _buildSectionTitle('About'),
                      Material(
                        color: colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () =>
                              setState(() => _showFullBio = !_showFullBio),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  description,
                                  maxLines: _showFullBio ? null : 4,
                                  overflow: _showFullBio
                                      ? TextOverflow.visible
                                      : TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(height: 1.45),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _showFullBio ? 'Show less' : 'Read more',
                                  style: TextStyle(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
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
