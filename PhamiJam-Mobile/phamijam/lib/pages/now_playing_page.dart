import 'package:audio_video_progress_bar/audio_video_progress_bar.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:marquee/marquee.dart';
import 'package:phamijam/components/add_to_playlist_sheet.dart';
import 'package:phamijam/components/download_action.dart';
import 'package:phamijam/components/edit_track_dialog.dart';
import 'package:phamijam/components/like_action.dart';
import 'package:phamijam/pages/artist_page.dart';
import 'package:phamijam/widgets/artist_line.dart';
import 'package:phamijam/pages/fullscreen_video_page.dart';
import 'package:phamijam/pages/lyrics_page.dart';
import 'package:phamijam/pages/queue_page.dart';
import 'package:phamijam/providers/library_provider.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/haptics.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';
import 'package:phamijam/widgets/pull_down_to_dismiss.dart';
import 'package:phamijam/widgets/remote_control_badge.dart';
import 'package:phamijam/components/repeat_count_sheet.dart';
import 'package:phamijam/components/sleep_timer_sheet.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/widgets/scrim_icon_button.dart';
import 'package:phamijam/widgets/swipe_back.dart';
import 'package:phamijam/widgets/track_video_view.dart';
import 'package:phamijam/widgets/volume_control.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/widgets/glass_surface.dart';

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  PlayerProvider? _player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _player = context.read<PlayerProvider>();
  }

  @override
  void dispose() {
    _player?.setVideoSurfaceHost(VideoSurfaceHost.none);
    super.dispose();
  }

  void _toggleVideoMode(PlayerProvider player) {
    player.setVideoSurfaceHost(
      player.videoSurfaceHost == VideoSurfaceHost.nowPlaying
          ? VideoSurfaceHost.none
          : VideoSurfaceHost.nowPlaying,
    );
  }

  void _openFullscreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const FullscreenVideoPage(),
        fullscreenDialog: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    return Consumer<PlayerProvider>(
      builder: (context, player, _) => ArtworkTheme(
        imageUrl: artworkColors ? player.currentTrack?.thumbnailUrl : null,
        child: Builder(builder: (context) => _buildPage(context, player)),
      ),
    );
  }

  Widget _buildPage(BuildContext context, PlayerProvider player) {
    final track = player.currentTrack;
    final library = context.watch<LibraryProvider>();
    final colorScheme = Theme.of(context).colorScheme;
    final showingVideo =
        !player.isRemoteControlling &&
        player.videoSurfaceHost == VideoSurfaceHost.nowPlaying;

    return PullDownToDismiss(
      child: SwipeBack(
        child: Scaffold(
          backgroundColor: colorScheme.surface,
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  colorScheme.primary.withValues(alpha: 0.35),
                  colorScheme.surface,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: track == null
                    ? Center(
                        child: Text(
                          'Nothing playing',
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      )
                    : Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: GlassIconButton(
                                    icon: Icons.keyboard_arrow_down_rounded,
                                    iconSize: 28,
                                    semanticLabel: 'Close',
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                  ),
                                ),
                              ),
                              Text(
                                'Now Playing',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: GlassIconButton(
                                    icon: volumeIcon(player.volume),
                                    semanticLabel: 'Volume',
                                    onPressed: () => showVolumeSheet(context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOut,
                            child: AspectRatio(
                              aspectRatio: showingVideo ? 16 / 9 : 1,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (showingVideo)
                                      TrackVideoView(player: player)
                                    else
                                      NetworkThumbnail(
                                        url: track.thumbnailUrl,
                                        fit: BoxFit.cover,
                                        iconSize: 40,
                                        hiResSize: 1080,
                                      ),
                                    if (player.isRemoteControlling)
                                      Positioned(
                                        left: 8,
                                        bottom: 8,
                                        child: RemoteControlBadge(
                                          deviceName:
                                              player
                                                  .remoteSession
                                                  ?.deviceName ??
                                              'device',
                                          size: 26,
                                        ),
                                      ),
                                    if (!player.isRemoteControlling)
                                      Positioned(
                                        right: 8,
                                        bottom: 8,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (showingVideo)
                                              ScrimIconButton(
                                                icon: Icons.fullscreen_rounded,
                                                onTap: () =>
                                                    _openFullscreen(context),
                                              ),
                                            if (showingVideo)
                                              const SizedBox(width: 8),
                                            ScrimIconButton(
                                              icon: showingVideo
                                                  ? Icons.image_rounded
                                                  : Icons.smart_display_rounded,
                                              onTap: () =>
                                                  _toggleVideoMode(player),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                onPressed: () {
                                  Haptics.confirm();
                                  toggleTrackLike(context, track);
                                },
                                icon: PopOnChange(
                                  trigger: library.isLiked(track),
                                  child: Icon(
                                    library.isLiked(track)
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () =>
                                    showAddToPlaylistSheet(context, track),
                                icon: Icon(
                                  Icons.playlist_add_rounded,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              PopupMenuButton<String>(
                                tooltip: '',
                                icon: Icon(
                                  Icons.more_vert_rounded,
                                  color: colorScheme.onSurface,
                                ),
                                onSelected: (value) {
                                  switch (value) {
                                    case 'lyrics':
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => const LyricsPage(),
                                        ),
                                      );
                                    case 'queue':
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => const QueuePage(),
                                        ),
                                      );
                                    case 'sleep_timer':
                                      showSleepTimerSheet(context);
                                    case 'repeat_count':
                                      showRepeatCountSheet(context);
                                    case 'download':
                                      toggleTrackDownload(context, track);
                                    case 'edit_trim':
                                      showEditTrackDialog(context, track);
                                    case 'share':
                                      ShareLinkService.shareTrack(
                                        context,
                                        track,
                                      );
                                  }
                                },
                                itemBuilder: (context) => [
                                  const AppMenuItem(
                                    value: 'lyrics',
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(Icons.lyrics_outlined),
                                      title: Text('Lyrics'),
                                    ),
                                  ),
                                  const AppMenuItem(
                                    value: 'queue',
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(Icons.queue_music_rounded),
                                      title: Text('Queue'),
                                    ),
                                  ),
                                  AppMenuItem(
                                    value: 'repeat_count',
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                        Icons.repeat_one_rounded,
                                      ),
                                      title: Text(
                                        player.repeatCountTotal != null
                                            ? 'Repeating '
                                                  '${player.repeatCountCurrent}'
                                                  ' of '
                                                  '${player.repeatCountTotal}'
                                            : 'Repeat this song…',
                                      ),
                                    ),
                                  ),
                                  AppMenuItem(
                                    value: 'sleep_timer',
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(
                                        player.hasSleepTimer
                                            ? Icons.bedtime_rounded
                                            : Icons.bedtime_outlined,
                                      ),
                                      title: Text(
                                        player.hasSleepTimer
                                            ? 'Sleep timer (on)'
                                            : 'Sleep timer',
                                      ),
                                    ),
                                  ),
                                  if ((track.videoId ?? '').isNotEmpty &&
                                      !track.isDriveSourced)
                                    AppMenuItem(
                                      value: 'download',
                                      child: ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          context
                                                  .read<DownloadsProvider>()
                                                  .isDownloaded(track.videoId)
                                              ? Icons.download_done_rounded
                                              : Icons.download_rounded,
                                        ),
                                        title: Text(
                                          context
                                                  .read<DownloadsProvider>()
                                                  .isDownloaded(track.videoId)
                                              ? 'Remove download'
                                              : 'Download',
                                        ),
                                      ),
                                    ),
                                  if ((track.videoId ?? '').isNotEmpty &&
                                      !track.isDriveSourced)
                                    const AppMenuItem(
                                      value: 'edit_trim',
                                      child: ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(
                                          Icons.content_cut_rounded,
                                        ),
                                        title: Text('Edit song'),
                                      ),
                                    ),
                                  if ((track.videoId ?? '').isNotEmpty &&
                                      !track.isDriveSourced)
                                    const AppMenuItem(
                                      value: 'share',
                                      child: ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: Icon(Icons.share_rounded),
                                        title: Text('Share'),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 30,
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final style = Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(fontSize: 22);
                                final width = _textWidth(track.title, style);
                                final reduceMotion = MediaQuery.of(
                                  context,
                                ).disableAnimations;
                                if (width <= constraints.maxWidth ||
                                    reduceMotion) {
                                  return Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style,
                                  );
                                }
                                return Marquee(
                                  text: track.title,
                                  style: style,
                                  blankSpace: 50,
                                  velocity: 28,
                                  pauseAfterRound: const Duration(seconds: 2),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Builder(
                            builder: (context) {
                              final onArtistTap = openArtistPageCallback(
                                context,
                                channelId: track.channelId,
                                artistName: track.artist,
                              );
                              final artistText = ArtistLine(
                                artist: track.artist,
                                title: track.title,
                                videoId: track.videoId,
                                maxLines: 2,
                                underlineArtist: onArtistTap != null,
                                style: Theme.of(context).textTheme.bodyLarge,
                              );
                              return onArtistTap == null
                                  ? artistText
                                  : GestureDetector(
                                      onTap: onArtistTap,
                                      child: artistText,
                                    );
                            },
                          ),
                          const SizedBox(height: 24),
                          ProgressBar(
                            progress: player.position,
                            total: player.duration,
                            barHeight: 4,
                            thumbRadius: 6,
                            timeLabelLocation: TimeLabelLocation.below,
                            timeLabelTextStyle: Theme.of(
                              context,
                            ).textTheme.bodySmall,
                            progressBarColor: colorScheme.primary,
                            baseBarColor: colorScheme.surfaceContainerHighest,
                            thumbColor: colorScheme.primary,
                            onSeek: player.seek,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                onPressed: () {
                                  Haptics.tap();
                                  player.toggleShuffle();
                                },
                                icon: Icon(
                                  Icons.shuffle_rounded,
                                  color: player.shuffle
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  Haptics.tap();
                                  player.previous();
                                },
                                iconSize: 34,
                                icon: Icon(
                                  Icons.skip_previous_rounded,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              Semantics(
                                button: true,
                                label: player.isLoadingTrack
                                    ? 'Loading'
                                    : (player.isPlaying ? 'Pause' : 'Play'),
                                child: GestureDetector(
                                  onTap: () {
                                    Haptics.tap();
                                    player.togglePlayPause();
                                  },
                                  child: PressBounce(
                                    child: Container(
                                      width: 64,
                                      height: 64,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: colorScheme.primary,
                                      ),
                                      child: player.isLoadingTrack
                                          ? Padding(
                                              padding: const EdgeInsets.all(18),
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.6,
                                                color: colorScheme.onPrimary,
                                              ),
                                            )
                                          : Icon(
                                              player.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: colorScheme.onPrimary,
                                              size: 34,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  Haptics.tap();
                                  player.next();
                                },
                                iconSize: 34,
                                icon: Icon(
                                  Icons.skip_next_rounded,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  Haptics.tap();
                                  player.cycleRepeatMode();
                                },
                                onLongPress: () {
                                  Haptics.tap();
                                  showRepeatCountSheet(context);
                                },
                                icon: Badge(
                                  isLabelVisible:
                                      player.repeatCountTotal != null,
                                  backgroundColor: colorScheme.primary,
                                  textColor: colorScheme.onPrimary,
                                  offset: const Offset(10, -6),
                                  label: Text(
                                    '${player.repeatCountCurrent}/'
                                    '${player.repeatCountTotal ?? 0}',
                                  ),
                                  child: Icon(
                                    player.repeatMode == PlayerRepeatMode.one
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    color:
                                        player.repeatMode ==
                                            PlayerRepeatMode.off
                                        ? colorScheme.onSurfaceVariant
                                        : colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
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

  double _textWidth(String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }
}
