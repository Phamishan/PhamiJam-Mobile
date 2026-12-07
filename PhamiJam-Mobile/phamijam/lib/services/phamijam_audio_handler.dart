import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/services/audio_stream_resolver.dart';
import 'package:phamijam/services/google_drive_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/playback_output.dart';
import 'package:phamijam/services/youtube_embed_engine.dart';

class PhamiJamAudioHandler extends BaseAudioHandler {
  PhamiJamAudioHandler({AudioStreamResolver? resolver, this.youtubeEmbed})
    : _resolver = resolver ?? AudioStreamResolver() {
    output = PlaybackOutput(player, youtubeEmbed);
    _wirePlayerStreams();
  }

  final AudioStreamResolver _resolver;
  final AudioPlayer player = AudioPlayer();
  final YouTubeEmbedEngine? youtubeEmbed;
  late final PlaybackOutput output;

  static const Map<String, String> _youtubeHttpHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Mobile Safari/537.36',
    'Referer': 'https://www.youtube.com/',
  };

  FutureOr<void> Function()? onPlayRequested;
  FutureOr<void> Function()? onPauseRequested;
  FutureOr<void> Function()? onNextRequested;
  FutureOr<void> Function()? onPreviousRequested;
  FutureOr<void> Function()? onStopRequested;

  String? Function(String videoId)? resolveLocalPath;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<PlaybackEvent>? _eventSub;
  StreamSubscription<Duration?>? _durationSub;
  int _loadRequestId = 0;
  int get loadRequestId => _loadRequestId;

  void _wirePlayerStreams() {
    _playerStateSub = output.playerStateStream.listen((state) {
      _pushPlaybackState(
        playing: state.playing,
        processingState: _mapProcessingState(state.processingState),
        position: output.position,
      );
    });

    _durationSub = output.durationStream.listen((value) {
      final item = mediaItem.value;
      if (!output.usingEmbed || item == null || value == null) return;
      if (value <= Duration.zero || item.duration == value) return;
      mediaItem.add(item.copyWith(duration: value));
    });

    _eventSub = player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        Log.e('audio', 'player reported an error', error, stackTrace);
      },
    );
  }

  void _pushPlaybackState({
    required bool playing,
    required AudioProcessingState processingState,
    Duration position = Duration.zero,
  }) {
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: playing,
        updatePosition: position,
        bufferedPosition: output.bufferedPosition,
        speed: output.speed,
      ),
    );
  }

  AudioProcessingState _mapProcessingState(ProcessingState state) {
    switch (state) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  Future<void> loadTrack(
    Track track, {
    Duration startAt = Duration.zero,
    bool autoPlay = true,
  }) async {
    final videoId = track.videoId;
    if (videoId == null || videoId.isEmpty) return;
    final requestId = ++_loadRequestId;

    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: cleanArtistName(track.artist),
        artUri: Uri.tryParse(track.thumbnailUrl),
        duration: track.duration,
        extras: {'videoId': videoId},
      ),
    );
    _pushPlaybackState(
      playing: autoPlay,
      processingState: AudioProcessingState.loading,
      position: startAt,
    );

    if (videoId.startsWith(driveTrackIdPrefix)) {
      final fileId = videoId.substring(driveTrackIdPrefix.length);
      Log.i('audio', 'loading Google Drive file for "${track.title}"');
      await output.useEmbed(false);
      final headers = await GoogleDriveService.streamHeaders(fileId);
      if (requestId != _loadRequestId) return;
      await player.setAudioSource(
        AudioSource.uri(GoogleDriveService.streamUri(fileId), headers: headers),
        initialPosition: startAt,
        preload: true,
      );
      if (requestId != _loadRequestId) return;
      if (autoPlay) unawaited(player.play());
      return;
    }

    final embed = youtubeEmbed;
    if (embed != null) {
      Log.i('audio', 'playing $videoId in the YouTube player');
      await output.useEmbed(true);
      await _activateAudioSession();
      if (requestId != _loadRequestId) return;
      await embed.load(videoId, startAt: startAt, autoPlay: autoPlay);
      return;
    }

    final localPath = resolveLocalPath?.call(videoId);
    if (localPath != null) {
      Log.i('audio', 'playing downloaded file for $videoId');
      await output.useEmbed(false);
      await player.setAudioSource(
        AudioSource.uri(Uri.file(localPath)),
        initialPosition: startAt,
      );
      if (requestId != _loadRequestId) return;
      if (autoPlay) unawaited(player.play());
      return;
    }

    await output.useEmbed(false);
    final resolveStopwatch = Stopwatch()..start();
    final resolved = await _resolver.resolve(videoId);
    Log.i(
      'audio',
      'resolved $videoId in ${resolveStopwatch.elapsedMilliseconds} ms '
          '(${resolved.audioUrls.length} audio candidates)',
    );
    if (requestId != _loadRequestId) {
      Log.i('audio', 'load for $videoId superseded by a newer request');
      return;
    }
    try {
      await _setYouTubeSource(
        resolved.audioUrls,
        position: startAt,
        autoPlay: autoPlay,
        requestId: requestId,
      );
    } catch (error) {
      if (requestId != _loadRequestId) return;
      Log.w(
        'audio',
        'cached stream URLs failed for $videoId, re-resolving',
        error,
      );
      _resolver.invalidate(videoId);
      final refreshed = await _resolver.resolve(videoId, forceRefresh: true);
      if (requestId != _loadRequestId) return;
      await _setYouTubeSource(
        refreshed.audioUrls,
        position: startAt,
        autoPlay: autoPlay,
        requestId: requestId,
      );
    }
  }

  Future<void> _activateAudioSession() async {
    try {
      final session = await AudioSession.instance;
      if (!session.isConfigured) {
        await session.configure(const AudioSessionConfiguration.music());
      }
      await session.setActive(true);
    } catch (error) {
      Log.w('audio', 'could not activate the audio session', error);
    }
  }

  Future<void> loadOnto(
    AudioPlayer target,
    Track track, {
    Duration startAt = Duration.zero,
  }) async {
    final videoId = track.videoId;
    if (videoId == null || videoId.isEmpty) return;

    if (videoId.startsWith(driveTrackIdPrefix)) {
      final fileId = videoId.substring(driveTrackIdPrefix.length);
      final headers = await GoogleDriveService.streamHeaders(fileId);
      await target.setAudioSource(
        AudioSource.uri(GoogleDriveService.streamUri(fileId), headers: headers),
        initialPosition: startAt,
        preload: true,
      );
      return;
    }

    final localPath = resolveLocalPath?.call(videoId);
    if (localPath != null) {
      await target.setAudioSource(
        AudioSource.uri(Uri.file(localPath)),
        initialPosition: startAt,
      );
      return;
    }

    debugPrint('[crossfade] loadOnto: resolving stream for $videoId');
    final resolveStopwatch = Stopwatch()..start();
    final resolved = await _resolver.resolve(videoId);
    debugPrint(
      '[crossfade] loadOnto: resolved in ${resolveStopwatch.elapsedMilliseconds}ms, ${resolved.audioUrls.length} candidate(s)',
    );
    Object? lastError;
    var candidateIndex = 0;
    for (final url in resolved.audioUrls) {
      candidateIndex++;
      debugPrint(
        '[crossfade] loadOnto: trying candidate $candidateIndex/${resolved.audioUrls.length}',
      );
      final candidateStopwatch = Stopwatch()..start();
      try {
        await target
            .setAudioSource(
              AudioSource.uri(url, headers: _youtubeHttpHeaders),
              initialPosition: startAt,
              preload: true,
            )
            .timeout(const Duration(seconds: 8));
        debugPrint(
          '[crossfade] loadOnto: candidate $candidateIndex succeeded in ${candidateStopwatch.elapsedMilliseconds}ms',
        );
        return;
      } catch (error) {
        debugPrint(
          '[crossfade] loadOnto: candidate $candidateIndex failed after ${candidateStopwatch.elapsedMilliseconds}ms: $error',
        );
        lastError = error;
      }
    }
    throw lastError ?? StateError('No playable audio candidates');
  }

  Future<void> reloadAfterStreamError(Track track) async {
    final videoId = track.videoId;
    if (videoId == null || videoId.isEmpty) return;
    final requestId = ++_loadRequestId;
    final resumeAt = output.position;
    Log.i('audio', 'reloading $videoId at ${resumeAt.inSeconds}s after error');
    final embed = youtubeEmbed;
    if (embed != null && output.usingEmbed) {
      await embed.load(videoId, startAt: resumeAt);
      return;
    }
    _resolver.invalidate(videoId);
    final resolved = await _resolver.resolve(videoId, forceRefresh: true);
    if (requestId != _loadRequestId) return;
    await _setYouTubeSource(
      resolved.audioUrls,
      position: resumeAt,
      autoPlay: true,
      requestId: requestId,
    );
  }

  Future<void> _setYouTubeSource(
    List<Uri> candidates, {
    required Duration position,
    required bool autoPlay,
    required int requestId,
  }) async {
    Object? lastError;
    var attempt = 0;
    for (final url in candidates) {
      attempt++;
      if (requestId != _loadRequestId) return;
      final attemptWatch = Stopwatch()..start();
      try {
        await player
            .setAudioSource(
              AudioSource.uri(url, headers: _youtubeHttpHeaders),
              initialPosition: position,
              preload: true,
            )
            .timeout(const Duration(seconds: 8));
        if (requestId != _loadRequestId) return;
        Log.i(
          'audio',
          'candidate $attempt/${candidates.length} worked in '
              '${attemptWatch.elapsedMilliseconds} ms',
        );
        if (autoPlay) unawaited(player.play());
        return;
      } catch (error) {
        Log.w(
          'audio',
          'candidate $attempt/${candidates.length} failed after '
              '${attemptWatch.elapsedMilliseconds} ms',
          error,
        );
        lastError = error;
      }
    }
    Log.e(
      'audio',
      'all ${candidates.length} stream candidates failed',
      lastError,
    );
    throw lastError ?? StateError('No playable audio candidates');
  }

  Future<void> prefetch(String videoId) async {
    if (youtubeEmbed != null) return;
    try {
      await _resolver.resolve(videoId);
    } catch (_) {}
  }

  Future<Uri?> videoOnlyUrlFor(String videoId) async =>
      youtubeEmbed != null ? null : _resolver.videoOnlyUrlFor(videoId);

  Future<List<Uri>> videoOnlyUrlsFor(String videoId) async =>
      youtubeEmbed != null ? const [] : _resolver.videoOnlyUrlsFor(videoId);

  @override
  Future<void> play() async {
    Log.i('audio', 'play requested from system controls');
    await onPlayRequested?.call();
  }

  @override
  Future<void> pause() async {
    Log.i('audio', 'pause requested from system controls');
    await onPauseRequested?.call();
  }

  @override
  Future<void> seek(Duration position) async => output.seek(position);

  @override
  Future<void> skipToNext() async {
    Log.i('audio', 'next requested from system controls');
    await onNextRequested?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    Log.i('audio', 'previous requested from system controls');
    await onPreviousRequested?.call();
  }

  @override
  Future<void> stop() async {
    Log.i('audio', 'stop requested');
    await onStopRequested?.call();
    await output.stop();
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    Log.i('audio', 'app task removed, stopping playback');
    await output.stop();
    await super.stop();
  }

  Future<void> dispose() async {
    await _playerStateSub?.cancel();
    await _eventSub?.cancel();
    await _durationSub?.cancel();
    await output.dispose();
    await player.dispose();
    youtubeEmbed?.dispose();
    _resolver.dispose();
  }
}
