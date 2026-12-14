import 'dart:async';

import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/youtube_clients.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class ResolvedStreams {
  const ResolvedStreams({
    required this.audioUrls,
    required this.videoOnlyUrls,
    required this.expiresAt,
  });

  final List<Uri> audioUrls;
  final List<Uri> videoOnlyUrls;
  final DateTime expiresAt;

  Uri? get videoOnlyUrl => videoOnlyUrls.isEmpty ? null : videoOnlyUrls.first;

  Uri get audioUrl => audioUrls.first;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class StreamResolutionException implements Exception {
  StreamResolutionException(this.videoId, this.cause);
  final String videoId;
  final Object? cause;

  @override
  String toString() =>
      'StreamResolutionException(videoId: $videoId, cause: $cause)';
}

class AudioStreamResolver {
  AudioStreamResolver({YoutubeExplode? client})
    : _yt = client ?? YoutubeExplode();

  final YoutubeExplode _yt;
  static final _ytClients = [YoutubeClients.visionOs];
  final Map<String, ResolvedStreams> _cache = {};
  final Map<String, Future<ResolvedStreams>> _inflight = {};

  Future<void> _resolveQueue = Future.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _resolveQueue;
    final completer = Completer<void>();
    _resolveQueue = completer.future;
    return previous.then((_) => action()).whenComplete(completer.complete);
  }

  Future<ResolvedStreams> resolve(String videoId, {bool forceRefresh = false}) {
    final cached = _cache[videoId];
    if (!forceRefresh && cached != null && !cached.isExpired) {
      return Future.value(cached);
    }
    final existing = _inflight[videoId];
    if (existing != null) return existing;

    final future = _serialized(() => _resolveUncached(videoId)).whenComplete(
      () {
        _inflight.remove(videoId);
      },
    );
    _inflight[videoId] = future;
    return future;
  }

  Future<ResolvedStreams> _resolveUncached(String videoId) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final watch = Stopwatch()..start();
      try {
        final manifest = await _getMergedManifest(
          videoId,
          requireWatchPage: true,
        );
        final resolved = _pickStreams(manifest);
        _cache[videoId] = resolved;
        Log.i(
          'resolver',
          'resolved $videoId in ${watch.elapsedMilliseconds} ms '
              '(attempt ${attempt + 1}: ${resolved.audioUrls.length} audio, '
              '${resolved.videoOnlyUrls.length} video-only)',
        );
        return resolved;
      } catch (error) {
        lastError = error;
        Log.w(
          'resolver',
          'attempt ${attempt + 1} failed for $videoId after '
              '${watch.elapsedMilliseconds} ms',
          error,
        );
        if (attempt == 0) {
          await Future.delayed(const Duration(milliseconds: 400));
        }
      }
    }
    Log.e('resolver', 'could not resolve $videoId', lastError);
    throw StreamResolutionException(videoId, lastError);
  }

  Future<StreamManifest> _getMergedManifest(
    String videoId, {
    required bool requireWatchPage,
  }) async {
    final completer = Completer<StreamManifest?>();
    var remaining = _ytClients.length;
    for (final client in _ytClients) {
      unawaited(
        _tryGetManifest(videoId, client, requireWatchPage).then((manifest) {
          remaining--;
          if (completer.isCompleted) return;
          if (manifest != null) {
            completer.complete(manifest);
          } else if (remaining == 0) {
            completer.complete(null);
          }
        }),
      );
    }
    final manifest = await completer.future;
    if (manifest == null) {
      throw StateError(
        'No client could resolve a stream manifest for $videoId',
      );
    }
    return manifest;
  }

  Future<StreamManifest?> _tryGetManifest(
    String videoId,
    YoutubeApiClient client,
    bool requireWatchPage,
  ) async {
    try {
      return await _yt.videos.streams.getManifest(
        videoId,
        ytClients: [client],
        requireWatchPage: requireWatchPage,
      );
    } catch (error) {
      Log.w(
        'resolver',
        'client ${client.runtimeType} failed for $videoId',
        error,
      );
      return null;
    }
  }

  static bool _isHeAac(AudioOnlyStreamInfo s) {
    final codec = s.audioCodec.toLowerCase();
    return codec.contains('mp4a.40.5') || codec.contains('mp4a.40.29');
  }

  List<Uri> _pickAudioCandidates(StreamManifest manifest) {
    final safeAudio = manifest.audioOnly.where((s) => !_isHeAac(s)).toList();
    final audio = safeAudio.isNotEmpty
        ? safeAudio
        : manifest.audioOnly.toList();
    final mp4Audio =
        audio.where((s) => s.container == StreamContainer.mp4).toList()
          ..sort((a, b) {
            final aLc = a.audioCodec.toLowerCase().contains('mp4a.40.2');
            final bLc = b.audioCodec.toLowerCase().contains('mp4a.40.2');
            if (aLc != bLc) return aLc ? -1 : 1;
            return b.bitrate.compareTo(a.bitrate);
          });
    final otherAudio = audio
        .where((s) => s.container != StreamContainer.mp4)
        .toList()
        .sortByBitrate();
    final muxed = manifest.muxed.toList().sortByBitrate();

    final urls = [
      ...muxed.map((s) => s.url),
      ...mp4Audio.map((s) => s.url),
      ...otherAudio.map((s) => s.url),
    ];
    if (urls.isEmpty) {
      throw StateError('No playable audio streams in manifest');
    }
    return urls;
  }

  ResolvedStreams _pickStreams(StreamManifest manifest) {
    final audioUrls = _pickAudioCandidates(manifest);

    return ResolvedStreams(
      audioUrls: audioUrls,
      videoOnlyUrls: _pickVideoCandidates(manifest),
      expiresAt: DateTime.now().add(const Duration(hours: 4)),
    );
  }

  static int _videoRank(VideoOnlyStreamInfo s) {
    final codec = s.videoCodec.toLowerCase();
    final isMp4 = s.container == StreamContainer.mp4;
    if (codec.startsWith('avc1') && isMp4) return 0;
    if (isMp4 && !codec.startsWith('av01')) return 1;
    if (!codec.startsWith('av01') && !codec.startsWith('vp09')) return 2;
    if (codec.startsWith('vp09')) return 3;
    return 4;
  }

  List<Uri> _pickVideoCandidates(StreamManifest manifest) {
    final muxed = manifest.muxed.toList();
    final all = manifest.videoOnly.toList();
    final small = all.where((s) => s.videoResolution.height <= 480).toList();
    final pool = small.isNotEmpty ? small : all;
    pool.sort((a, b) {
      final byRank = _videoRank(a).compareTo(_videoRank(b));
      if (byRank != 0) return byRank;
      return b.bitrate.compareTo(a.bitrate);
    });
    return [...muxed.map((s) => s.url), ...pool.map((s) => s.url)];
  }

  Future<Uri?> videoOnlyUrlFor(String videoId) async {
    final resolved = await resolve(videoId);
    return resolved.videoOnlyUrl;
  }

  Future<List<Uri>> videoOnlyUrlsFor(String videoId) async {
    final resolved = await resolve(videoId);
    return resolved.videoOnlyUrls;
  }

  void invalidate(String videoId) => _cache.remove(videoId);

  void dispose() => _yt.close();
}
