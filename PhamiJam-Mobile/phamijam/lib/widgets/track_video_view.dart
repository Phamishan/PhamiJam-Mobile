import 'package:flutter/material.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/widgets/video_surface.dart';
import 'package:phamijam/widgets/youtube_video_embed.dart';
import 'package:provider/provider.dart';

class TrackVideoView extends StatefulWidget {
  const TrackVideoView({super.key, required this.player});
  final PlayerProvider player;

  @override
  State<TrackVideoView> createState() => _TrackVideoViewState();
}

class _TrackVideoViewState extends State<TrackVideoView> {
  final Set<String> _unavailable = <String>{};

  @override
  Widget build(BuildContext context) {
    final quality = context.select<SettingsProvider, VideoQuality>(
      (s) => s.videoQuality,
    );
    final videoId = context.select<PlayerProvider, String?>(
      (p) => p.currentTrack?.videoId,
    );
    final canEmbed =
        quality == VideoQuality.high &&
        videoId != null &&
        videoId.isNotEmpty &&
        !videoId.startsWith('drive:') &&
        !_unavailable.contains(videoId);
    if (!canEmbed) return VideoSurface(player: widget.player);
    return YouTubeVideoEmbed(
      player: widget.player,
      videoId: videoId,
      onUnavailable: (id) {
        if (mounted) setState(() => _unavailable.add(id));
      },
    );
  }
}
