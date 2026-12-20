import 'package:flutter/material.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/components/add_to_playlist_sheet.dart';
import 'package:phamijam/components/download_action.dart';
import 'package:phamijam/components/like_action.dart';
import 'package:phamijam/models/channel.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/pages/artist_page.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/youtube_service.dart';
import 'package:phamijam/widgets/mini_player.dart';
import 'package:phamijam/widgets/section_header.dart';
import 'package:phamijam/widgets/swipe_back.dart';
import 'package:phamijam/widgets/track_tile.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:phamijam/widgets/play_button.dart';

String _formatCount(String raw) {
  final value = int.tryParse(raw);
  if (value == null) return raw;
  if (value >= 1000000) {
    final millions = value / 1000000;
    return '${millions.toStringAsFixed(millions.truncateToDouble() == millions ? 0 : 1)}M';
  }
  if (value >= 1000) {
    final thousands = value / 1000;
    return '${thousands.toStringAsFixed(thousands.truncateToDouble() == thousands ? 0 : 1)}K';
  }
  return '$value';
}

class YoutubeChannelPage extends StatefulWidget {
  final String channelId;
  final String channelName;

  const YoutubeChannelPage({
    super.key,
    required this.channelId,
    required this.channelName,
  });

  @override
  State<YoutubeChannelPage> createState() => _YoutubeChannelPageState();
}

class _YoutubeChannelPageState extends State<YoutubeChannelPage> {
  Channel? _channel;
  List<Track> _videos = const [];
  bool _loading = true;
  String? _error;
  bool _showFullDescription = false;
  late final Future<int> _yourPlays = ListeningStats.artistPlaysThisYear(
    artistName: widget.channelName,
    channelId: widget.channelId,
  ).catchError((Object _) => 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        YoutubeService.fetchChannelInfo(widget.channelId),
        YoutubeService.fetchChannelVideos(widget.channelId),
      ]);
      if (!mounted) return;
      setState(() {
        _channel = results[0] as Channel?;
        _videos = results[1] as List<Track>;
        _loading = false;
      });
    } catch (error) {
      Log.w('browse', 'load failed', error);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Couldn't load this channel.";
      });
    }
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
    final channel = _channel;
    final displayName = cleanArtistName(channel?.name ?? widget.channelName);
    final subscribers = (channel?.subscriberCount ?? '').isEmpty
        ? ''
        : '${_formatCount(channel!.subscriberCount)} subscribers';
    final description = channel?.description ?? '';
    final mostStreamed = [..._videos]
      ..sort((a, b) => (b.viewCount ?? 0).compareTo(a.viewCount ?? 0));
    final topStreamed = mostStreamed.take(5).toList();
    ArtworkScope.setImageUrl(context, channel?.thumbnailUrl);
    final isThisChannelPlaying =
        isPlaying &&
        currentTrackId != null &&
        _videos.any((t) => t.id == currentTrackId);

    return SwipeBack(
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        extendBody: true,
        bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: ProfileHero(
                imageUrl: channel?.thumbnailUrl ?? '',
                overline: 'Channel',
                title: displayName,
                subtitle: subscribers,
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_loading && _error == null && _videos.isNotEmpty) ...[
                      Row(
                        children: [
                          PlayButton(
                            isPlaying: isThisChannelPlaying,
                            onTap: () => isThisChannelPlaying
                                ? player.togglePlayPause()
                                : player.shufflePlay(_videos),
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
                              if (engine == SearchEngine.youtubeMusic) {
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute(
                                    builder: (_) => ArtworkScope(
                                      child: ArtistPage(
                                        channelId: widget.channelId,
                                        artistName: widget.channelName,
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
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      GestureDetector(
                        onTap: () => setState(
                          () => _showFullDescription = !_showFullDescription,
                        ),
                        child: Text(
                          description,
                          maxLines: _showFullDescription ? null : 3,
                          overflow: _showFullDescription
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: Theme.of(
                            context,
                          ).textTheme.bodyMedium?.copyWith(height: 1.4),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: TrackListSkeleton(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
              )
            else if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 24,
                  ),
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
                ),
              )
            else if (_videos.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      'No videos found for this channel.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              )
            else ...[
              if (topStreamed.isNotEmpty) ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: SectionHeader(title: 'Most streamed'),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate((context, i) {
                      final track = topStreamed[i];
                      return TrackTile(
                        index: i + 1,
                        track: track,
                        isActive: currentTrackId == track.id,
                        onTap: () =>
                            player.playQueue(topStreamed, startIndex: i),
                        onPlayNext: () => player.playNext(track),
                        onAddToQueue: () => player.addToQueue(track),
                        onMore: () => showAddToPlaylistSheet(context, track),
                        isLiked: library.isLiked(track),
                        onToggleLike: () => toggleTrackLike(context, track),
                        isDownloaded: downloads.isDownloaded(track.videoId),
                        downloadProgress: downloads.progressFor(track.videoId),
                        onToggleDownload: () =>
                            toggleTrackDownload(context, track),
                        onCancelDownload: track.videoId == null
                            ? null
                            : () => downloads.cancelDownload(track.videoId!),
                      );
                    }, childCount: topStreamed.length),
                  ),
                ),
              ],
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: SectionHeader(title: 'Latest released'),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, i) {
                    final track = _videos[i];
                    return TrackTile(
                      index: i + 1,
                      track: track,
                      isActive: currentTrackId == track.id,
                      onTap: () => player.playQueue(_videos, startIndex: i),
                      onPlayNext: () => player.playNext(track),
                      onAddToQueue: () => player.addToQueue(track),
                      onMore: () => showAddToPlaylistSheet(context, track),
                      isLiked: library.isLiked(track),
                      onToggleLike: () => toggleTrackLike(context, track),
                      isDownloaded: downloads.isDownloaded(track.videoId),
                      downloadProgress: downloads.progressFor(track.videoId),
                      onToggleDownload: () =>
                          toggleTrackDownload(context, track),
                      onCancelDownload: track.videoId == null
                          ? null
                          : () => downloads.cancelDownload(track.videoId!),
                    );
                  }, childCount: _videos.length),
                ),
              ),
            ],
            const SliverToBoxAdapter(child: FloatingPlayerSpacer()),
          ],
        ),
      ),
    );
  }
}
