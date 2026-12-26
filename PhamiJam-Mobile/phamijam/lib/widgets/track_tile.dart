import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:phamijam/services/haptics.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/edit_drive_song_dialog.dart';
import 'package:phamijam/components/edit_track_dialog.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/widgets/artist_line.dart';
import 'package:phamijam/widgets/network_thumbnail.dart';

String formatPlayCount(int value) {
  String trim(double v) {
    final text = v.toStringAsFixed(v >= 100 ? 0 : 1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  if (value >= 1000000000) return '${trim(value / 1000000000)}B';
  if (value >= 1000000) return '${trim(value / 1000000)}M';
  if (value >= 1000) return '${trim(value / 1000)}K';
  return '$value';
}

class TrackTile extends StatefulWidget {
  final Track track;
  final int? index;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onMore;
  final VoidCallback? onArtistTap;
  final VoidCallback? onPlayNext;
  final VoidCallback? onAddToQueue;
  final Future<bool> Function()? onRemove;
  final bool isLiked;
  final VoidCallback? onToggleLike;
  final bool isDownloaded;
  final double? downloadProgress;
  final VoidCallback? onToggleDownload;
  final VoidCallback? onCancelDownload;
  final String? playlistId;
  final String? playlistName;
  final bool unavailable;
  final bool showPlays;
  final int? reorderIndex;

  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
    this.index,
    this.isActive = false,
    this.onMore,
    this.onArtistTap,
    this.onPlayNext,
    this.onAddToQueue,
    this.onRemove,
    this.isLiked = false,
    this.onToggleLike,
    this.isDownloaded = false,
    this.downloadProgress,
    this.onToggleDownload,
    this.onCancelDownload,
    this.playlistId,
    this.playlistName,
    this.unavailable = false,
    this.showPlays = false,
    this.reorderIndex,
  });

  @override
  State<TrackTile> createState() => _TrackTileState();
}

class _TrackTileState extends State<TrackTile> {
  bool _hovering = false;

  bool get _canEdit =>
      widget.track.videoId != null &&
      widget.track.videoId!.isNotEmpty &&
      !widget.track.isDriveSourced;

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString();
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final activeColor = widget.isActive
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;
    final tile = MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Container(
          decoration: BoxDecoration(
            color: widget.selected
                ? colorScheme.primary.withValues(alpha: _hovering ? 0.24 : 0.2)
                : widget.isActive
                ? colorScheme.primary.withValues(alpha: _hovering ? 0.16 : 0.12)
                : _hovering
                ? colorScheme.surfaceContainerHigh
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: widget.selectionMode
                    ? Icon(
                        widget.selected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: widget.selected
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                        size: 20,
                      )
                    : widget.isActive
                    ? Icon(
                        Icons.graphic_eq_rounded,
                        color: colorScheme.primary,
                        size: 18,
                      )
                    : widget.index != null
                    ? (_hovering
                          ? Icon(
                              Icons.play_arrow_rounded,
                              color: colorScheme.primary,
                              size: 18,
                            )
                          : Text(
                              '${widget.index}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ))
                    : Icon(
                        Icons.music_note_rounded,
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.6,
                        ),
                        size: 18,
                      ),
              ),
              const SizedBox(width: 4),
              NetworkThumbnail(
                url: widget.track.thumbnailUrl,
                width: 40,
                height: 40,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: widget.unavailable
                            ? activeColor.withValues(alpha: 0.45)
                            : activeColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    widget.unavailable
                        ? Text(
                            'Not available on YouTube',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colorScheme.error),
                          )
                        : widget.onArtistTap == null
                        ? ArtistLine(
                            artist: widget.track.artist,
                            title: widget.track.title,
                            videoId: widget.track.videoId,
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        : GestureDetector(
                            onTap: widget.onArtistTap,
                            child: ArtistLine(
                              artist: widget.track.artist,
                              title: widget.track.title,
                              videoId: widget.track.videoId,
                              underlineArtist: true,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              widget.showPlays && (widget.track.viewCount ?? 0) > 0
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _formatDuration(widget.track.duration),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '${formatPlayCount(widget.track.viewCount!)} plays',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    )
                  : Text(
                      _formatDuration(widget.track.duration),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
              if (widget.onToggleLike != null)
                IconButton(
                  onPressed: () {
                    Haptics.confirm();
                    widget.onToggleLike?.call();
                  },
                  icon: PopOnChange(
                    trigger: widget.isLiked,
                    child: Icon(
                      widget.isLiked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: colorScheme.onSurface,
                      size: 18,
                    ),
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  splashRadius: 22,
                ),
              if (widget.onMore != null ||
                  widget.onPlayNext != null ||
                  widget.onRemove != null ||
                  widget.onAddToQueue != null ||
                  widget.onToggleDownload != null ||
                  widget.track.isDriveSourced ||
                  _canEdit) ...[
                const SizedBox(width: 2),
                if (widget.downloadProgress != null)
                  SizedBox(
                    width: 34,
                    height: 34,
                    child: widget.onCancelDownload == null
                        ? Padding(
                            padding: const EdgeInsets.all(9),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              value: widget.downloadProgress! > 0
                                  ? widget.downloadProgress
                                  : null,
                            ),
                          )
                        : IconButton(
                            onPressed: widget.onCancelDownload,
                            splashRadius: 18,
                            padding: EdgeInsets.zero,
                            icon: Stack(
                              alignment: Alignment.center,
                              children: [
                                CircularProgressIndicator(
                                  strokeWidth: 2,
                                  value: widget.downloadProgress! > 0
                                      ? widget.downloadProgress
                                      : null,
                                ),
                                Icon(
                                  Icons.stop_rounded,
                                  size: 14,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                  )
                else
                  PopupMenuButton<String>(
                    tooltip: '',
                    padding: const EdgeInsets.all(13),
                    splashRadius: 22,
                    onSelected: (value) {
                      if (value == 'add_to_playlist') {
                        widget.onMore?.call();
                      } else if (value == 'play_next') {
                        Haptics.confirm();
                        widget.onPlayNext?.call();
                        AppFlushbar.success(context, 'Playing next');
                      } else if (value == 'remove') {
                        widget.onRemove?.call();
                      } else if (value == 'add_to_queue') {
                        Haptics.confirm();
                        widget.onAddToQueue?.call();
                        AppFlushbar.success(context, 'Added to queue');
                      } else if (value == 'toggle_like') {
                        Haptics.confirm();
                        widget.onToggleLike?.call();
                      } else if (value == 'download') {
                        widget.onToggleDownload?.call();
                      } else if (value == 'edit_trim') {
                        showEditTrackDialog(
                          context,
                          widget.track,
                          playlistId: widget.playlistId,
                          playlistName: widget.playlistName,
                        );
                      } else if (value == 'edit_names') {
                        showEditDriveSongDialog(
                          context,
                          videoId: widget.track.videoId!,
                          title: widget.track.title,
                          artist: widget.track.artist,
                        );
                      } else if (value == 'share') {
                        ShareLinkService.shareTrack(context, widget.track);
                      }
                    },
                    itemBuilder: (context) => [
                      if (widget.onPlayNext != null)
                        const AppMenuItem(
                          value: 'play_next',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.playlist_play_rounded),
                            title: Text('Play next'),
                          ),
                        ),
                      if (widget.onAddToQueue != null)
                        const AppMenuItem(
                          value: 'add_to_queue',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.queue_music_rounded),
                            title: Text('Add to queue'),
                          ),
                        ),
                      if (widget.onToggleLike != null)
                        AppMenuItem(
                          value: 'toggle_like',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              widget.isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                            ),
                            title: Text(
                              widget.isLiked
                                  ? 'Remove from Liked Songs'
                                  : 'Add to Liked Songs',
                            ),
                          ),
                        ),
                      if (widget.onMore != null)
                        const AppMenuItem(
                          value: 'add_to_playlist',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.playlist_add_rounded),
                            title: Text('Add to playlist'),
                          ),
                        ),
                      if (widget.onToggleDownload != null)
                        AppMenuItem(
                          value: 'download',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              widget.isDownloaded
                                  ? Icons.download_done_rounded
                                  : Icons.download_rounded,
                            ),
                            title: Text(
                              widget.isDownloaded
                                  ? 'Remove download'
                                  : 'Download',
                            ),
                          ),
                        ),
                      if (_canEdit)
                        const AppMenuItem(
                          value: 'edit_trim',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.content_cut_rounded),
                            title: Text('Edit song'),
                          ),
                        ),
                      if (widget.track.isDriveSourced)
                        const AppMenuItem(
                          value: 'edit_names',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.edit_rounded),
                            title: Text('Edit artist and title'),
                          ),
                        ),
                      if (_canEdit)
                        const AppMenuItem(
                          value: 'share',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.share_rounded),
                            title: Text('Share'),
                          ),
                        ),
                      if (widget.onRemove != null)
                        AppMenuItem(
                          value: 'remove',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.remove_circle_outline_rounded,
                              color: colorScheme.error,
                            ),
                            title: Text(
                              'Remove',
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ),
                        ),
                    ],
                    child: Icon(
                      Icons.more_horiz_rounded,
                      color: colorScheme.onSurfaceVariant,
                      size: 18,
                    ),
                  ),
              ],
              if (widget.reorderIndex != null)
                ReorderableDragStartListener(
                  index: widget.reorderIndex!,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4, right: 2),
                    child: Icon(
                      Icons.drag_handle_rounded,
                      size: 22,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (widget.selectionMode) return tile;
    if (widget.onPlayNext == null && widget.onRemove == null) return tile;

    final DismissDirection direction;
    if (widget.onPlayNext != null && widget.onRemove != null) {
      direction = DismissDirection.horizontal;
    } else if (widget.onPlayNext != null) {
      direction = DismissDirection.startToEnd;
    } else {
      direction = DismissDirection.endToStart;
    }

    return Dismissible(
      key: ValueKey('track-tile-${widget.track.id}'),
      direction: direction,
      dismissThresholds: {
        if (widget.onPlayNext != null) DismissDirection.startToEnd: 0.3,
        if (widget.onRemove != null) DismissDirection.endToStart: 0.4,
      },
      confirmDismiss: (dismissDirection) async {
        Haptics.swipe();
        if (dismissDirection == DismissDirection.startToEnd) {
          widget.onPlayNext?.call();
          if (context.mounted) {
            AppFlushbar.success(context, 'Added to play next');
          }
          return false;
        }
        if (dismissDirection == DismissDirection.endToStart) {
          return await widget.onRemove?.call() ?? false;
        }
        return false;
      },
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: colorScheme.primary.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(Icons.playlist_play_rounded, color: colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              'Play next',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: colorScheme.error.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Remove',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.delete_rounded, color: colorScheme.error),
          ],
        ),
      ),
      child: tile,
    );
  }
}
