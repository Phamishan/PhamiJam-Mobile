import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';
import 'package:phamijam/models/edited_song_trim.dart';
import 'package:phamijam/models/playlist.dart';
import 'package:phamijam/models/track.dart';
import 'package:phamijam/services/drive_duration_cache_service.dart';
import 'package:phamijam/services/google_drive_service.dart'
    show driveTrackIdPrefix;
import 'package:phamijam/services/listen_along_service.dart';
import 'package:phamijam/services/listening_history_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/phamijam_audio_handler.dart';
import 'package:phamijam/services/playback_session_sync_service.dart';
import 'package:phamijam/services/playback_state_service.dart';
import 'package:phamijam/services/autoplay_service.dart';
import 'package:phamijam/services/crossfade_controller.dart';
import 'package:phamijam/services/skip_tracking_service.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';
import 'package:phamijam/services/unavailable_songs_service.dart';

enum PlayerRepeatMode { off, all, one }

enum VideoSurfaceHost { none, nowPlaying, fullscreen }

class _LoadSuperseded implements Exception {
  const _LoadSuperseded();
}

class PlayerProvider extends ChangeNotifier with WidgetsBindingObserver {
  PlayerProvider({required PhamiJamAudioHandler audioHandler})
    : _audioHandler = audioHandler {
    WidgetsBinding.instance.addObserver(this);
    _audioHandler.onPlayRequested = togglePlayPause;
    _audioHandler.onPauseRequested = togglePlayPause;
    _audioHandler.onNextRequested = next;
    _audioHandler.onPreviousRequested = previous;
    _audioHandler.onStopRequested = dismissPlayback;
    _playerStateSub = _audioHandler.player.playerStateStream.listen(
      _handlePlayerStateChange,
    );
    _positionSub = _audioHandler.player.positionStream.listen((pos) {
      notifyListeners();
      _checkNearEndFallback(pos);
      _checkCrossfadeTrigger(pos);
    });
    _durationSub = _audioHandler.player.durationStream.listen((liveDuration) {
      notifyListeners();
      _maybeCacheDriveDuration(liveDuration);
    });
    _errorSub = _audioHandler.player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stackTrace) =>
          _handleStreamError(error),
    );
    _remoteSessionSub = PlaybackSessionSyncService.watchOtherSession().listen((
      session,
    ) {
      _remoteSession = session;
      if (_isRemoteControlling && session == null) {
        _isRemoteControlling = false;
      }
      notifyListeners();
    });
    _incomingCommandsSub = PlaybackSessionSyncService.watchIncomingCommands()
        .listen(_handleIncomingCommands);
    _sessionHeartbeat = Timer.periodic(const Duration(seconds: 45), (_) {
      if (!_isRemoteControlling && isPlaying) _pushSessionIfHosting();
    });
    _nowPlayingHeartbeat = Timer.periodic(const Duration(seconds: 12), (_) {
      _pushNowPlayingIfActive();
    });
    _restoreVolume();
    _restoreSession();
    _restoreLastPlaylist();
  }

  final PhamiJamAudioHandler _audioHandler;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<PlaybackEvent>? _errorSub;
  StreamSubscription<RemoteSession?>? _remoteSessionSub;
  StreamSubscription<List<RemoteCommand>>? _incomingCommandsSub;
  Timer? _sessionHeartbeat;
  Timer? _nowPlayingHeartbeat;
  Timer? _volumeCommandThrottle;
  double? _pendingVolumeCommandValue;
  Timer? _sleepTimer;
  DateTime? _sleepTimerEndsAt;
  bool _pauseAtTrackEndScheduled = false;

  String? _listenAlongFriendUid;
  String? _listenAlongFriendName;
  StreamSubscription<FriendNowPlaying?>? _listenAlongSub;
  String? _listenAlongLastAppliedVideoId;

  Track? _currentTrack;
  List<Track> _queue = [];
  List<Track> _originalQueue = [];
  int _queueIndex = -1;
  Playlist? _currentSourcePlaylist;
  String? _restoredSourcePlaylistId;
  String? _lastPlaylistId;
  String? get sourcePlaylistId =>
      _currentSourcePlaylist?.id ?? _restoredSourcePlaylistId;
  String? get lastPlaylistId => _lastPlaylistId;
  Track? suggestedRemovalTrack;
  Playlist? suggestedRemovalPlaylist;
  bool _shuffle = false;
  PlayerRepeatMode _repeatMode = PlayerRepeatMode.off;
  int? _repeatCountTotal;
  int _repeatCountPlayed = 0;
  String? _repeatCountTrackId;
  PlayerRepeatMode _repeatModeAfterCount = PlayerRepeatMode.off;
  int? get repeatCountTotal =>
      _currentTrack?.id == _repeatCountTrackId ? _repeatCountTotal : null;
  int get repeatCountCurrent => _repeatCountPlayed + 1;

  void repeatCurrentTrack(int times) {
    final track = _currentTrack;
    if (_isRemoteControlling || track == null || times < 2) return;
    _exitListenAlongIfActive();
    if (_repeatCountTotal == null) {
      _repeatModeAfterCount = _repeatMode == PlayerRepeatMode.one
          ? PlayerRepeatMode.off
          : _repeatMode;
    }
    _repeatCountTotal = times;
    _repeatCountPlayed = 0;
    _repeatCountTrackId = track.id;
    _repeatMode = PlayerRepeatMode.one;
    Log.i(
      'player',
      'repeat ${_desc(track)} $times times, then '
          '${_repeatModeAfterCount.name}',
    );
    notifyListeners();
    _pushSessionIfHosting();
  }

  void cancelRepeatCount() {
    if (_repeatCountTotal == null) return;
    _endRepeatCount('cancelled');
    notifyListeners();
    _pushSessionIfHosting();
  }

  void _endRepeatCount(String reason) {
    if (_repeatCountTotal == null) return;
    Log.i('player', 'counted repeat ended ($reason)');
    _repeatCountTotal = null;
    _repeatCountPlayed = 0;
    _repeatCountTrackId = null;
    if (_repeatMode == PlayerRepeatMode.one) {
      _repeatMode = _repeatModeAfterCount;
    }
  }

  double _volume = 0.8;
  VideoSurfaceHost _videoSurfaceHost = VideoSurfaceHost.none;
  bool _loaded = false;
  bool _isLoadingTrack = false;
  Duration _pendingResumePosition = Duration.zero;
  bool _endHandled = false;
  DateTime? _lastAutoAdvanceAt;
  DateTime? _lastStreamErrorAt;
  Track? _activePlayTrack;
  DateTime? _activePlayStartedAt;

  RemoteSession? _remoteSession;
  bool _isRemoteControlling = false;
  String? _dismissedRemoteKey;

  EditedSongTrim? Function(String videoId, [String? playlistId])? _trimLookup;
  Duration? _trimStart;
  Duration? _trimEnd;

  void bindEditedSongsLookup(
    EditedSongTrim? Function(String videoId, [String? playlistId]) lookup,
  ) {
    _trimLookup = lookup;
  }

  bool Function()? _autoplayEnabledLookup;
  YTMusic? _ytmusic;
  String? _autoplayAttemptedSeedVideoId;
  final CrossfadeController _crossfade = CrossfadeController();
  bool Function()? _crossfadeEnabledLookup;
  Duration Function()? _crossfadeDurationLookup;

  void bindAutoplayEnabled(bool Function() lookup) {
    _autoplayEnabledLookup = lookup;
  }

  void bindCrossfade({
    required bool Function() isEnabled,
    required Duration Function() duration,
  }) {
    _crossfadeEnabledLookup = isEnabled;
    _crossfadeDurationLookup = duration;
  }

  Future<YTMusic?> _ensureYtMusic() async {
    final existing = _ytmusic;
    if (existing != null) return existing;
    try {
      final created = await YTMusic.create();
      _ytmusic = created;
      return created;
    } catch (error) {
      Log.e('player', 'failed to init YTMusic (autoplay)', error);
      return null;
    }
  }

  Future<bool> _tryAppendAutoplayContinuation() async {
    if (_autoplayEnabledLookup?.call() != true) return false;
    final seedVideoId = _autoplaySeedVideoId();
    if (seedVideoId == null) {
      Log.i('autoplay', 'no YouTube song in the queue to continue from');
      return false;
    }
    if (_autoplayAttemptedSeedVideoId == seedVideoId) return false;
    _autoplayAttemptedSeedVideoId = seedVideoId;

    final ytmusic = await _ensureYtMusic();
    if (ytmusic == null) return false;
    final excludeIds = _queue.map((t) => t.videoId).whereType<String>().toSet();
    final continuation = await AutoplayService.fetchAutoplayContinuation(
      ytmusic,
      seedVideoId,
      excludeVideoIds: excludeIds,
    );
    Log.i(
      'autoplay',
      'fetched ${continuation.length} songs after $seedVideoId',
    );
    if (continuation.isEmpty) return false;
    _queue = List<Track>.from(_queue)..addAll(continuation);
    _originalQueue = List<Track>.from(_originalQueue)..addAll(continuation);
    return true;
  }

  String? _autoplaySeedVideoId() {
    bool usable(String? id) =>
        id != null && id.isNotEmpty && !id.startsWith(driveTrackIdPrefix);
    final current = _currentTrack?.videoId;
    if (usable(current)) return current;
    final last = _queueIndex.clamp(-1, _queue.length - 1);
    for (var i = last; i >= 0; i--) {
      final id = _queue[i].videoId;
      if (usable(id)) return id;
    }
    return null;
  }

  Duration? get trimStart => _trimStart;
  Duration? get trimEnd => _trimEnd;

  Duration _clampToTrim(Duration value) {
    var result = value;
    final start = _trimStart;
    final end = _trimEnd;
    if (start != null && result < start) result = start;
    if (end != null && result > end) result = end;
    return result;
  }

  Future<void> _restoreVolume() async {
    final saved = await PlaybackStateService.loadVolume();
    if (saved == null) return;
    _volume = saved.clamp(0.0, 1.0);
    await _audioHandler.player.setVolume(_volume);
    notifyListeners();
  }

  Future<void> _restoreLastPlaylist() async {
    final id = await PlaybackStateService.loadLastPlaylistId();
    if (id == null || _lastPlaylistId != null) return;
    _lastPlaylistId = id;
    notifyListeners();
  }

  Future<void> _restoreSession() async {
    final saved = await PlaybackStateService.load();
    if (saved == null) return;
    _queue = saved.queue;
    _originalQueue = saved.originalQueue;
    _queueIndex = saved.queueIndex;
    _currentTrack = _queue[_queueIndex];
    _shuffle = saved.shuffle;
    _restoredSourcePlaylistId = saved.sourcePlaylistId;
    _repeatMode = PlayerRepeatMode.values.firstWhere(
      (m) => m.name == saved.repeatMode,
      orElse: () => PlayerRepeatMode.off,
    );
    _pendingResumePosition = Duration.zero;
    _loaded = false;
    Log.i(
      'player',
      'restored saved session: ${_queue.length} songs, index $_queueIndex, '
          'current ${_desc(_currentTrack!)}, shuffle=$_shuffle, '
          'repeat=${_repeatMode.name}',
    );
    notifyListeners();
  }

  void _persistSession() {
    PlaybackStateService.save(
      queue: _queue,
      originalQueue: _originalQueue,
      queueIndex: _queueIndex,
      position: position,
      shuffle: _shuffle,
      repeatMode: _repeatMode.name,
      sourcePlaylistId: sourcePlaylistId,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _persistSession();
    }
  }

  void _finalizeActivePlay() {
    final track = _activePlayTrack;
    final startedAt = _activePlayStartedAt;
    _activePlayTrack = null;
    _activePlayStartedAt = null;
    if (track == null || startedAt == null) return;
    ListeningHistoryService.logPlay(
      track: track,
      startedAt: startedAt,
      listened: position,
    );
  }

  void _discardActivePlay() {
    _activePlayTrack = null;
    _activePlayStartedAt = null;
  }

  void _beginActivePlay(Track? track) {
    _activePlayTrack = track;
    _activePlayStartedAt = DateTime.now();
  }

  bool _autoAdvanceRateLimited() {
    final last = _lastAutoAdvanceAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(milliseconds: 800)) {
      return true;
    }
    _lastAutoAdvanceAt = DateTime.now();
    return false;
  }

  static const int _maxConsecutiveStreamErrors = 3;
  int _consecutiveStreamErrors = 0;

  Future<void> _handleStreamError(Object error) async {
    final track = _currentTrack;
    if (track == null) return;
    if (_isLoadingTrack || _crossfade.isActive) return;
    final last = _lastStreamErrorAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _lastStreamErrorAt = DateTime.now();
    Log.w(
      'player',
      'stream error while playing ${_desc(track)} at '
          '${position.inSeconds}s, trying to reload',
      error,
    );
    try {
      await _audioHandler.reloadAfterStreamError(track);
      _consecutiveStreamErrors = 0;
      Log.i('player', 'reload after stream error succeeded');
    } catch (reloadError) {
      _noteIfUnavailable(track, reloadError);
      if (UnavailableSongs.instance.contains(track.videoId)) {
        Log.w('player', '${_desc(track)} is no longer available, skipping');
        playbackErrorMessage = 'Couldn\'t play "${track.title}" - skipped.';
        notifyListeners();
        if (_autoAdvanceRateLimited()) return;
        await _localNext();
        return;
      }
      _consecutiveStreamErrors++;
      Log.e(
        'player',
        'reload after stream error failed '
            '($_consecutiveStreamErrors/$_maxConsecutiveStreamErrors)',
        reloadError,
      );
      if (_consecutiveStreamErrors >= _maxConsecutiveStreamErrors) {
        _consecutiveStreamErrors = 0;
        playbackErrorMessage =
            "Having trouble playing music - check your connection.";
        notifyListeners();
        return;
      }
      if (_autoAdvanceRateLimited()) return;
      _localNext();
    }
  }

  ProcessingState? _lastLoggedProcessingState;
  bool? _lastLoggedPlaying;

  void _handlePlayerStateChange(PlayerState state) {
    if (state.processingState != _lastLoggedProcessingState ||
        state.playing != _lastLoggedPlaying) {
      _lastLoggedProcessingState = state.processingState;
      _lastLoggedPlaying = state.playing;
      Log.i(
        'player',
        'state: ${state.processingState.name}, playing=${state.playing}'
            '${_currentTrack == null ? '' : ' (${_desc(_currentTrack!)})'}',
      );
    }
    notifyListeners();

    if (state.processingState == ProcessingState.completed) {
      _handleTrackEnded();
    } else if (state.processingState == ProcessingState.ready) {
      _endHandled = false;
      _consecutiveStreamErrors = 0;
    }
  }

  void _checkNearEndFallback(Duration pos) {
    if (_isRemoteControlling || _endHandled || _isLoadingTrack) return;
    final track = _currentTrack;
    if (track == null) return;
    final trackDuration = _trimEnd ?? duration;
    if (trackDuration <= Duration.zero) return;
    if (!_loaded || !_audioHandler.player.playing) return;
    if (pos < trackDuration - const Duration(milliseconds: 700)) return;
    _handleTrackEnded();
  }

  void _handleTrackEnded() {
    if (_endHandled) return;
    if (_crossfade.isActive) return;
    _endHandled = true;
    Log.i(
      'player',
      'track ended: ${_currentTrack == null ? 'none' : _desc(_currentTrack!)}',
    );

    if (_pauseAtTrackEndScheduled) {
      Log.i('player', 'sleep timer (end of track) paused playback');
      _pauseAtTrackEndScheduled = false;
      _exitListenAlongIfActive();
      _audioHandler.player.pause();
      notifyListeners();
      return;
    }

    if (_listenAlongFriendUid != null) return;

    final track = _currentTrack;
    final playlist = _currentSourcePlaylist;
    final videoId = track?.videoId;
    if (playlist != null && videoId != null && videoId.isNotEmpty) {
      SkipTrackingService.recordCompleted(playlist.id, videoId);
    }
    if (_autoAdvanceRateLimited()) return;
    if (_repeatCountTotal != null) {
      _repeatCountPlayed++;
      final done =
          _repeatCountPlayed >= _repeatCountTotal! ||
          _currentTrack?.id != _repeatCountTrackId;
      if (done) {
        _endRepeatCount('finished $_repeatCountPlayed plays');
        notifyListeners();
        _pushSessionIfHosting();
        _localNext();
        return;
      }
      Log.i(
        'player',
        'counted repeat: play ${_repeatCountPlayed + 1} of $_repeatCountTotal',
      );
      notifyListeners();
    }
    if (_repeatMode == PlayerRepeatMode.one) {
      Log.i('player', 'repeat one: replaying current track');
      _replayCurrentTrack();
    } else {
      _localNext();
    }
  }

  static const Duration _crossfadeLeadIn = Duration(milliseconds: 2500);
  String? _crossfadeAttemptedForTrackId;

  void _checkCrossfadeTrigger(Duration pos) {
    if (_isRemoteControlling || _endHandled || _isLoadingTrack) return;
    if (_crossfade.isActive) return;
    if (_listenAlongFriendUid != null) return;
    if (_repeatMode == PlayerRepeatMode.one) return;
    if (_pauseAtTrackEndScheduled) return;
    if (_crossfadeEnabledLookup?.call() != true) return;
    if (_crossfadeAttemptedForTrackId == _currentTrack?.id) return;

    final crossfadeDuration = _crossfadeDurationLookup?.call();
    if (crossfadeDuration == null || crossfadeDuration <= Duration.zero) {
      return;
    }

    final track = _currentTrack;
    if (track == null) return;
    final trackDuration = _trimEnd ?? duration;
    if (trackDuration <= Duration.zero) return;
    if (trackDuration <= crossfadeDuration + _crossfadeLeadIn) return;
    if (!_loaded || !_audioHandler.player.playing) return;
    if (pos <= Duration.zero) return;
    final remaining = trackDuration - pos;
    if (remaining > crossfadeDuration + _crossfadeLeadIn) return;

    int? nextIndex;
    if (_queueIndex < _queue.length - 1) {
      nextIndex = _queueIndex + 1;
    } else if (_repeatMode == PlayerRepeatMode.all && _queue.isNotEmpty) {
      nextIndex = 0;
    }
    if (nextIndex == null) return;
    final nextTrack = _queue[nextIndex];
    if (nextTrack.videoId == null || nextTrack.videoId!.isEmpty) return;

    debugPrint(
      '[crossfade] trigger fired: remaining=$remaining crossfadeDuration=$crossfadeDuration next=${nextTrack.title}',
    );
    _crossfadeAttemptedForTrackId = track.id;
    _recordOutgoingTrackCompleted();
    unawaited(
      _beginCrossfade(
        nextIndex: nextIndex,
        nextTrack: nextTrack,
        crossfadeDuration: crossfadeDuration,
      ),
    );
  }

  void _recordOutgoingTrackCompleted() {
    final track = _currentTrack;
    final playlist = _currentSourcePlaylist;
    final videoId = track?.videoId;
    if (playlist == null || videoId == null || videoId.isEmpty) return;
    SkipTrackingService.recordCompleted(playlist.id, videoId);
  }

  Future<void> _beginCrossfade({
    required int nextIndex,
    required Track nextTrack,
    required Duration crossfadeDuration,
  }) async {
    final targetVolume = _volume;
    Log.i(
      'crossfade',
      'starting to ${_desc(nextTrack)} (${crossfadeDuration.inMilliseconds} ms)',
    );
    await _crossfade.begin(
      crossfadeDuration: crossfadeDuration,
      targetVolume: targetVolume,
      remainingOnMain: () {
        final trackDuration = _trimEnd ?? duration;
        if (trackDuration <= Duration.zero) return Duration.zero;
        final rem = trackDuration - position;
        return rem > Duration.zero ? rem : Duration.zero;
      },
      load: (fadePlayer) async {
        final nextVideoId = nextTrack.videoId!;
        final trim = _trimLookup?.call(nextVideoId, _currentSourcePlaylist?.id);
        final start = trim != null
            ? Duration(milliseconds: trim.startMs)
            : Duration.zero;
        await _audioHandler.loadOnto(fadePlayer, nextTrack, startAt: start);
      },
      setMainVolume: (volume) async {
        try {
          await _audioHandler.player.setVolume(volume);
        } catch (_) {}
      },
      onHandoff: (fadePlayer, crossRamp) async {
        _queueIndex = nextIndex;
        _currentTrack = nextTrack;
        notifyListeners();
        final handedOff = await _startTrackFromFadePlayer(
          nextTrack,
          fadePlayer,
          crossRamp,
        );
        Log.i(
          'crossfade',
          handedOff
              ? 'handed off to main player'
              : 'handoff failed, falling back to a normal start',
        );
        notifyListeners();
        _persistSession();
        return handedOff;
      },
      onFallback: (startAt) async {
        Log.w('crossfade', 'fallback start at ${startAt.inSeconds}s');
        _queueIndex = nextIndex;
        _currentTrack = nextTrack;
        notifyListeners();
        final started = await _tryStartTrack(nextTrack, startAt: startAt);
        notifyListeners();
        _persistSession();
        if (!started) {
          _consecutiveStreamErrors++;
          await _localNext();
        }
      },
    );
  }

  Future<void> _recordPotentialSkip() async {
    final track = _currentTrack;
    final playlist = _currentSourcePlaylist;
    final videoId = track?.videoId;
    if (track == null ||
        playlist == null ||
        videoId == null ||
        videoId.isEmpty) {
      return;
    }
    final trackDuration = duration;
    if (trackDuration <= Duration.zero) return;
    final playedFraction =
        position.inMilliseconds / trackDuration.inMilliseconds;
    if (playedFraction >= SkipTrackingService.consideredSkippedBeforeFraction) {
      return;
    }
    final count = await SkipTrackingService.recordSkip(playlist.id, videoId);
    Log.i(
      'player',
      'early skip of ${_desc(track)} in "${playlist.title}" (count $count)',
    );
    if (count >= SkipTrackingService.skipThreshold) {
      suggestedRemovalTrack = track;
      suggestedRemovalPlaylist = playlist;
      notifyListeners();
    }
  }

  DateTime? get sleepTimerEndsAt => _sleepTimerEndsAt;
  bool get isSleepTimerEndOfTrackScheduled => _pauseAtTrackEndScheduled;
  bool get hasSleepTimer =>
      _sleepTimerEndsAt != null || _pauseAtTrackEndScheduled;

  void setSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _pauseAtTrackEndScheduled = false;
    _sleepTimerEndsAt = DateTime.now().add(duration);
    Log.i('player', 'sleep timer set for ${duration.inMinutes} min');
    _sleepTimer = Timer(duration, () {
      Log.i('player', 'sleep timer fired, pausing');
      _sleepTimer = null;
      _sleepTimerEndsAt = null;
      _exitListenAlongIfActive();
      _audioHandler.player.pause();
      notifyListeners();
    });
    notifyListeners();
  }

  void setSleepTimerEndOfTrack() {
    Log.i('player', 'sleep timer set to end of track');
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEndsAt = null;
    _pauseAtTrackEndScheduled = true;
    notifyListeners();
  }

  void cancelSleepTimer() {
    Log.i('player', 'sleep timer cancelled');
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEndsAt = null;
    _pauseAtTrackEndScheduled = false;
    notifyListeners();
  }

  Future<void> dismissSkipSuggestion() async {
    final track = suggestedRemovalTrack;
    final playlist = suggestedRemovalPlaylist;
    suggestedRemovalTrack = null;
    suggestedRemovalPlaylist = null;
    notifyListeners();
    final videoId = track?.videoId;
    if (playlist != null && videoId != null && videoId.isNotEmpty) {
      await SkipTrackingService.clearForTrack(playlist.id, videoId);
    }
  }

  bool get isListeningAlong => _listenAlongFriendUid != null;
  String? get listenAlongFriendUid => _listenAlongFriendUid;
  String? get listenAlongFriendName => _listenAlongFriendName;

  Future<void> startListenAlong(
    String friendUid, {
    required String friendDisplayName,
  }) async {
    if (friendUid.isEmpty) return;
    Log.i('listenalong', 'start listening along with friend');
    _crossfade.cancel();
    _exitRemoteControl();
    await _listenAlongSub?.cancel();
    unawaited(ListenAlongService.clearNowPlaying());

    _listenAlongFriendUid = friendUid;
    _listenAlongFriendName = friendDisplayName;
    _listenAlongLastAppliedVideoId = null;
    notifyListeners();

    _listenAlongSub = ListenAlongService.watchFriendNowPlaying(
      friendUid,
    ).listen(_applyFriendNowPlaying);
  }

  void stopListenAlong() {
    if (_listenAlongFriendUid == null) return;
    Log.i('listenalong', 'stop listening along');
    unawaited(_listenAlongSub?.cancel());
    _listenAlongSub = null;
    _listenAlongFriendUid = null;
    _listenAlongFriendName = null;
    _listenAlongLastAppliedVideoId = null;
    notifyListeners();
  }

  void _exitListenAlongIfActive() {
    if (_listenAlongFriendUid == null) return;
    stopListenAlong();
  }

  Future<void> _applyFriendNowPlaying(FriendNowPlaying? data) async {
    if (_listenAlongFriendUid == null) return;
    final currentTrack = data?.currentTrack;
    if (currentTrack == null) {
      if (_listenAlongLastAppliedVideoId != null && isPlaying) {
        await _localTogglePlayPause();
      }
      return;
    }
    final videoId = currentTrack.videoId;
    if (videoId == null || videoId.isEmpty) return;

    final estimatedPosition = data!.isPlaying
        ? data.position + DateTime.now().difference(data.updatedAt)
        : data.position;
    final target = estimatedPosition < Duration.zero
        ? Duration.zero
        : estimatedPosition;

    _currentSourcePlaylist = null;
    _restoredSourcePlaylistId = null;
    _originalQueue = List<Track>.from(data.queue);
    _queue = List<Track>.from(data.queue);
    _queueIndex = data.queueIndex;

    final isNewTrack = videoId != _listenAlongLastAppliedVideoId;
    if (isNewTrack) {
      Log.i(
        'listenalong',
        'friend changed track to ${_desc(currentTrack)}, '
            'joining at ${target.inSeconds}s',
      );
      _listenAlongLastAppliedVideoId = videoId;
      _currentTrack = currentTrack;
      notifyListeners();
      await _tryStartTrack(
        currentTrack,
        startAt: target,
        overrideTrim: true,
        trimStartOverride: data.trimStart,
        trimEndOverride: data.trimEnd,
      );
      notifyListeners();
      _persistSession();
    } else {
      _currentTrack = currentTrack;
      notifyListeners();
      _prefetchUpcomingTracks();
      final drift = (target - position).abs();
      if (drift > const Duration(seconds: 3)) {
        Log.i('listenalong', 'drifted ${drift.inSeconds}s, re-syncing');
        _audioHandler.player.seek(target);
      }
    }

    if (_listenAlongFriendUid == null) return;
    if (data.isPlaying != isPlaying) {
      await _localTogglePlayPause();
    }
  }

  void _pushNowPlayingIfActive() {
    if (_listenAlongFriendUid != null || _isRemoteControlling) return;
    if (_queue.isEmpty || _queueIndex < 0 || _queueIndex >= _queue.length) {
      return;
    }
    if (_queue[_queueIndex].videoId == null) return;
    unawaited(
      ListenAlongService.pushNowPlaying(
        queue: _queue,
        queueIndex: _queueIndex,
        position: position,
        isPlaying: isPlaying,
        trimStart: _trimStart,
        trimEnd: _trimEnd,
      ),
    );
  }

  RemoteSession? get remoteSession => _remoteSession;
  bool get isRemoteControlling => _isRemoteControlling;
  bool get shouldShowRemoteBanner {
    if (_isRemoteControlling) return false;
    final session = _remoteSession;
    if (session == null || !session.isLive) return false;
    final key = session.currentTrack?.videoId;
    return key != null && key != _dismissedRemoteKey;
  }

  void dismissRemoteBanner() {
    _dismissedRemoteKey = _remoteSession?.currentTrack?.videoId;
    notifyListeners();
  }

  Future<void> enterRemoteControl() async {
    if (_remoteSession == null) return;
    Log.i('remote', 'now controlling another device');
    _crossfade.cancel();
    if (_currentTrack != null) {
      await _audioHandler.player.pause();
    }
    _isRemoteControlling = true;
    notifyListeners();
  }

  void _exitRemoteControl() {
    if (!_isRemoteControlling) return;
    Log.i('remote', 'stopped controlling another device');
    _isRemoteControlling = false;
    notifyListeners();
  }

  Future<void> resumeRemoteSessionLocally() async {
    final session = _remoteSession;
    final track = session?.currentTrack;
    if (session == null || track == null) return;
    Log.i('remote', 'taking over session locally: ${_desc(track)}');
    _isRemoteControlling = false;
    _originalQueue = List<Track>.from(session.queue);
    _queue = List<Track>.from(session.queue);
    _queueIndex = session.queueIndex;
    _shuffle = session.shuffle;
    _repeatMode = PlayerRepeatMode.values.firstWhere(
      (m) => m.name == session.repeatMode,
      orElse: () => PlayerRepeatMode.off,
    );
    _currentTrack = track;
    notifyListeners();
    await _tryStartTrack(track, startAt: session.position);
    notifyListeners();
    _persistSession();
  }

  void _pushSessionIfHosting() {
    if (_isRemoteControlling) return;
    final track = _currentTrack;
    if (track == null || track.videoId == null) return;
    PlaybackSessionSyncService.pushSession(
      queue: _queue,
      queueIndex: _queueIndex,
      position: position,
      isPlaying: isPlaying,
      volume: _volume,
      shuffle: _shuffle,
      repeatMode: _repeatMode.name,
    );
  }

  Future<void> _handleIncomingCommands(List<RemoteCommand> commands) async {
    if (commands.isNotEmpty) _crossfade.cancel();
    for (final command in commands) {
      Log.i(
        'remote',
        'received command ${command.type.name} from other device',
      );
      await PlaybackSessionSyncService.ackCommand(command.id);
      switch (command.type) {
        case RemoteCommandType.play:
          if (!_audioHandler.player.playing) await _localTogglePlayPause();
          break;
        case RemoteCommandType.pause:
          if (_audioHandler.player.playing) await _localTogglePlayPause();
          break;
        case RemoteCommandType.next:
          await _localNext();
          break;
        case RemoteCommandType.previous:
          await _localPrevious();
          break;
        case RemoteCommandType.setVolume:
          final value = command.value;
          if (value != null) _localSetVolume(value);
          break;
        case RemoteCommandType.playTrack:
          final track = command.track;
          if (track != null) await _applyRemotePlayTrack(track);
          break;
      }
    }
  }

  Future<void> _applyRemotePlayTrack(Track track) async {
    _currentSourcePlaylist = null;
    _restoredSourcePlaylistId = null;
    _originalQueue = [track];
    _queue = [track];
    _queueIndex = 0;
    _currentTrack = track;
    notifyListeners();
    await _tryStartTrack(track);
    notifyListeners();
    _persistSession();
    _pushSessionIfHosting();
  }

  Track? get currentTrack =>
      _isRemoteControlling ? _remoteSession?.currentTrack : _currentTrack;
  bool get isPlaying => _isRemoteControlling
      ? (_remoteSession?.isPlaying ?? false)
      : _audioHandler.player.playing;
  bool get shuffle =>
      _isRemoteControlling ? (_remoteSession?.shuffle ?? false) : _shuffle;
  PlayerRepeatMode get repeatMode {
    if (!_isRemoteControlling) return _repeatMode;
    return PlayerRepeatMode.values.firstWhere(
      (m) => m.name == _remoteSession?.repeatMode,
      orElse: () => PlayerRepeatMode.off,
    );
  }

  double get volume =>
      _isRemoteControlling ? (_remoteSession?.volume ?? _volume) : _volume;
  Duration get position => _isRemoteControlling
      ? (_remoteSession?.position ?? Duration.zero)
      : (_loaded ? _audioHandler.player.position : _pendingResumePosition);
  Duration get duration {
    if (_isRemoteControlling) {
      return _remoteSession?.currentTrack?.duration ??
          _currentTrack?.duration ??
          Duration.zero;
    }
    final known = _currentTrack?.duration ?? Duration.zero;
    if (known > Duration.zero && !(_currentTrack?.isDriveSourced ?? false)) {
      return known;
    }
    final live = _loaded ? _audioHandler.player.duration : null;
    if (live != null && live > Duration.zero) return live;
    return known;
  }

  void _maybeCacheDriveDuration(Duration? liveDuration) {
    if (liveDuration == null || liveDuration <= Duration.zero) return;
    final track = _currentTrack;
    final videoId = track?.videoId;
    if (track == null || videoId == null || !track.isDriveSourced) return;
    final fileId = videoId.substring(driveTrackIdPrefix.length);
    if (fileId.isEmpty) return;
    unawaited(DriveDurationCacheService.setDuration(fileId, liveDuration));
  }

  List<Track> get queue => List.unmodifiable(
    _isRemoteControlling ? (_remoteSession?.queue ?? const []) : _queue,
  );
  int get queueIndex =>
      _isRemoteControlling ? (_remoteSession?.queueIndex ?? -1) : _queueIndex;
  bool get hasTrack => _isRemoteControlling
      ? _remoteSession?.currentTrack != null
      : _currentTrack != null;
  bool get isLoadingTrack => _isRemoteControlling ? false : _isLoadingTrack;
  VideoSurfaceHost get videoSurfaceHost => _videoSurfaceHost;

  Future<List<Uri>> videoOnlyUrlsForCurrentTrack() {
    final track = _currentTrack;
    final videoId = track?.videoId;
    if (track == null || videoId == null || videoId.isEmpty) {
      return Future.value(const []);
    }
    if (track.isDriveSourced) return Future.value(const []);
    return _audioHandler.videoOnlyUrlsFor(videoId);
  }

  void setVideoSurfaceHost(VideoSurfaceHost host) {
    if (_videoSurfaceHost == host) return;
    _videoSurfaceHost = host;
    notifyListeners();
  }

  Future<void> _startTrack(
    Track track, {
    Duration startAt = Duration.zero,
    bool overrideTrim = false,
    Duration? trimStartOverride,
    Duration? trimEndOverride,
  }) async {
    _finalizeActivePlay();
    _beginActivePlay(track);
    _loaded = true;
    _isLoadingTrack = true;

    if (overrideTrim) {
      _trimStart = trimStartOverride;
      _trimEnd = trimEndOverride;
    } else {
      final videoId = track.videoId;
      final trim = (videoId != null && videoId.isNotEmpty)
          ? _trimLookup?.call(videoId, _currentSourcePlaylist?.id)
          : null;
      _trimStart = trim != null ? Duration(milliseconds: trim.startMs) : null;
      _trimEnd = trim != null ? Duration(milliseconds: trim.endMs) : null;
    }
    final effectiveStartAt = _clampToTrim(
      startAt == Duration.zero && _trimStart != null ? _trimStart! : startAt,
    );

    notifyListeners();
    final loadStopwatch = Stopwatch()..start();
    Log.i(
      'player',
      'loading ${_desc(track)} start=${effectiveStartAt.inSeconds}s'
          '${_trimStart != null ? ' trim=${_trimStart!.inSeconds}-${_trimEnd?.inSeconds}s' : ''}',
    );
    final loading = _audioHandler.loadTrack(track, startAt: effectiveStartAt);
    final requestId = _audioHandler.loadRequestId;
    bool superseded() => _audioHandler.loadRequestId != requestId;
    try {
      await loading;
      if (superseded()) throw const _LoadSuperseded();
      await _audioHandler.player.setVolume(_volume);
      Log.i(
        'player',
        'loaded ${_desc(track)} in ${loadStopwatch.elapsedMilliseconds} ms '
            '(duration ${duration.inSeconds}s)',
      );
      _prefetchUpcomingTracks();
      _pushSessionIfHosting();
      _pushNowPlayingIfActive();
    } on _LoadSuperseded {
      Log.i('player', 'load of ${_desc(track)} replaced by a newer request');
      rethrow;
    } catch (error, stackTrace) {
      if (superseded()) {
        Log.i(
          'player',
          'load of ${_desc(track)} replaced by a newer request ($error)',
        );
        throw const _LoadSuperseded();
      }
      _discardActivePlay();
      Log.e(
        'player',
        'load FAILED for ${_desc(track)} after '
            '${loadStopwatch.elapsedMilliseconds} ms',
        error,
        stackTrace,
      );
      rethrow;
    } finally {
      if (!superseded()) {
        _isLoadingTrack = false;
        notifyListeners();
      }
    }
  }

  Future<bool> _startTrackFromFadePlayer(
    Track track,
    AudioPlayer fadePlayer,
    Future<void> Function() crossRamp,
  ) async {
    _finalizeActivePlay();
    _beginActivePlay(track);
    _loaded = true;
    _isLoadingTrack = true;

    final videoId = track.videoId;
    final trim = (videoId != null && videoId.isNotEmpty)
        ? _trimLookup?.call(videoId, _currentSourcePlaylist?.id)
        : null;
    _trimStart = trim != null ? Duration(milliseconds: trim.startMs) : null;
    _trimEnd = trim != null ? Duration(milliseconds: trim.endMs) : null;
    notifyListeners();

    final preloadAt = _clampToTrim(
      fadePlayer.position + const Duration(milliseconds: 400),
    );
    final loading = _audioHandler.loadTrack(
      track,
      startAt: preloadAt,
      autoPlay: false,
    );
    final requestId = _audioHandler.loadRequestId;
    bool superseded() => _audioHandler.loadRequestId != requestId;
    try {
      await loading;
      if (superseded()) return true;

      await _audioHandler.player.setVolume(0);
      await _audioHandler.player.seek(
        _clampToTrim(fadePlayer.position + const Duration(milliseconds: 120)),
      );
      unawaited(_audioHandler.player.play());
      await crossRamp();
      _prefetchUpcomingTracks();
      _pushSessionIfHosting();
      _pushNowPlayingIfActive();
      return true;
    } catch (error) {
      if (superseded()) return true;
      _discardActivePlay();
      debugPrint('[crossfade] handoff to main player failed: $error');
      return false;
    } finally {
      if (!superseded()) {
        _isLoadingTrack = false;
        notifyListeners();
      }
    }
  }

  static const int _prefetchWindow = 5;
  void _prefetchUpcomingTracks() {
    if (_queue.isEmpty) return;
    final seen = <int>{_queueIndex};
    var index = _queueIndex;
    for (var i = 0; i < _prefetchWindow; i++) {
      if (index < _queue.length - 1) {
        index++;
      } else if (_repeatMode == PlayerRepeatMode.all) {
        index = 0;
      } else {
        break;
      }
      if (!seen.add(index)) break;
      final videoId = _queue[index].videoId;
      if (videoId == null || videoId.isEmpty) continue;
      if (videoId.startsWith(driveTrackIdPrefix)) continue;
      if (UnavailableSongs.instance.contains(videoId)) continue;
      _audioHandler.prefetch(videoId);
    }
  }

  void _noteIfUnavailable(Track track, Object error) {
    final text = error.toString();
    final id = track.videoId;
    if (id != null &&
        !id.startsWith(driveTrackIdPrefix) &&
        (text.contains('VideoUnplayableException') ||
            text.contains('VideoUnavailableException') ||
            text.contains('is unplayable') ||
            text.contains('is unavailable'))) {
      UnavailableSongs.instance.add(id);
    }
  }

  static const String _driveRefusedMessage =
      "Google Drive is blocking downloads from this folder right now. "
      "Try again later.";

  bool _driveRefusedLastStart = false;

  static bool _isDriveRefusal(Track track, Object error) {
    if (!(track.videoId ?? '').startsWith(driveTrackIdPrefix)) return false;
    final text = error.toString();
    return text.contains('-1102') ||
        text.contains('permission to access') ||
        text.contains('403');
  }

  Future<bool> _tryStartTrack(
    Track track, {
    Duration startAt = Duration.zero,
    bool overrideTrim = false,
    Duration? trimStartOverride,
    Duration? trimEndOverride,
  }) async {
    try {
      await _startTrack(
        track,
        startAt: startAt,
        overrideTrim: overrideTrim,
        trimStartOverride: trimStartOverride,
        trimEndOverride: trimEndOverride,
      );
      _driveRefusedLastStart = false;
      return true;
    } on _LoadSuperseded {
      return true;
    } catch (error) {
      if (_isDriveRefusal(track, error)) {
        Log.w('player', 'Google Drive refused ${_desc(track)}', error);
        _driveRefusedLastStart = true;
        return false;
      }
      _driveRefusedLastStart = false;
      _noteIfUnavailable(track, error);
      if (UnavailableSongs.instance.contains(track.videoId)) {
        Log.w('player', '${_desc(track)} is unavailable, not retrying', error);
        return false;
      }
      Log.w('player', 'start failed for ${_desc(track)}, retrying once', error);
    }
    final failedRequestId = _audioHandler.loadRequestId;
    await Future.delayed(const Duration(milliseconds: 700));
    if (_audioHandler.loadRequestId != failedRequestId) {
      Log.i('player', 'skipping retry of ${_desc(track)}: playback moved on');
      return true;
    }
    try {
      await _startTrack(
        track,
        startAt: startAt,
        overrideTrim: overrideTrim,
        trimStartOverride: trimStartOverride,
        trimEndOverride: trimEndOverride,
      );
      return true;
    } on _LoadSuperseded {
      return true;
    } catch (error) {
      Log.e('player', 'retry also failed for ${_desc(track)}', error);
      _noteIfUnavailable(track, error);
      _driveRefusedLastStart = _isDriveRefusal(track, error);
      return false;
    }
  }

  Future<void> playQueue(
    List<Track> tracks, {
    int startIndex = 0,
    Playlist? sourcePlaylist,
  }) async {
    if (tracks.isEmpty) return;
    _crossfade.cancel();
    final clampedStart = startIndex.clamp(0, tracks.length - 1);
    final startTrack = tracks[clampedStart];

    if (_isRemoteControlling) {
      final videoId = startTrack.videoId;
      if (videoId != null && videoId.isNotEmpty) {
        await PlaybackSessionSyncService.sendCommand(
          RemoteCommandType.playTrack,
          track: startTrack,
        );
        return;
      }
    }

    Log.i(
      'player',
      'playQueue: ${tracks.length} songs from '
          '${sourcePlaylist == null ? 'no playlist' : '"${sourcePlaylist.title}" (${sourcePlaylist.isMixed ? 'mixed' : (sourcePlaylist.isFromYoutube ? 'YouTube' : 'local')})'}, '
          'start index $clampedStart, first ${_desc(startTrack)}, shuffle=$_shuffle',
    );
    if (!_isRemoteControlling) unawaited(_recordPotentialSkip());
    _exitRemoteControl();
    _exitListenAlongIfActive();
    _endRepeatCount('new queue');
    _currentSourcePlaylist = sourcePlaylist;
    _restoredSourcePlaylistId = null;
    if (sourcePlaylist != null && sourcePlaylist.id != _lastPlaylistId) {
      _lastPlaylistId = sourcePlaylist.id;
      unawaited(PlaybackStateService.saveLastPlaylistId(sourcePlaylist.id));
    }
    _originalQueue = List<Track>.from(tracks);

    if (_shuffle) {
      final rest = tracks.where((t) => t.id != startTrack.id).toList()
        ..shuffle();
      _queue = [startTrack, ...rest];
      _queueIndex = 0;
    } else {
      _queue = List<Track>.from(tracks);
      _queueIndex = clampedStart;
    }

    _currentTrack = _queue[_queueIndex];
    notifyListeners();
    await _startCurrentIndexWithFallback();
    notifyListeners();
    _persistSession();
  }

  Future<void> _startCurrentIndexWithFallback({
    List<String>? failedTitles,
  }) async {
    final track = _currentTrack;
    if (track == null) return;
    final titles = failedTitles ?? <String>[];
    final started = await _tryStartTrack(track);
    if (started) {
      _consecutiveStreamErrors = 0;
      if (titles.isNotEmpty) {
        playbackErrorMessage =
            '${_formatCouldNotPlayMessage(titles)} Skipped to the next song.';
        notifyListeners();
      }
      return;
    }
    if (_driveRefusedLastStart) {
      _consecutiveStreamErrors = 0;
      playbackErrorMessage = _driveRefusedMessage;
      notifyListeners();
      return;
    }
    titles.add(track.title);
    _consecutiveStreamErrors++;
    Log.w(
      'player',
      'could not start ${_desc(track)} '
          '($_consecutiveStreamErrors/$_maxConsecutiveStreamErrors failures)',
    );
    if (_consecutiveStreamErrors >= _maxConsecutiveStreamErrors ||
        _queueIndex >= _queue.length - 1) {
      Log.e('player', 'giving up, showing error for: ${titles.join(' | ')}');
      _consecutiveStreamErrors = 0;
      playbackErrorMessage = _formatCouldNotPlayMessage(titles);
      notifyListeners();
      return;
    }
    _queueIndex++;
    _currentTrack = _queue[_queueIndex];
    notifyListeners();
    await _startCurrentIndexWithFallback(failedTitles: titles);
  }

  String _formatCouldNotPlayMessage(List<String> titles) {
    if (titles.isEmpty) return "Couldn't play this song.";
    if (titles.length == 1) return 'Couldn\'t play "${titles.first}".';
    final list = titles.map((t) => '"$t"').join(', ');
    return "Couldn't play $list.";
  }

  String? playbackErrorMessage;

  void consumePlaybackError() {
    playbackErrorMessage = null;
  }

  void shufflePlay(List<Track> tracks, {Playlist? sourcePlaylist}) {
    if (tracks.isEmpty) return;
    _shuffle = true;
    final randomIndex = Random().nextInt(tracks.length);
    playQueue(tracks, startIndex: randomIndex, sourcePlaylist: sourcePlaylist);
  }

  Future<void> togglePlayPause() async {
    _exitListenAlongIfActive();
    if (_isRemoteControlling) {
      await PlaybackSessionSyncService.sendCommand(
        isPlaying ? RemoteCommandType.pause : RemoteCommandType.play,
      );
      return;
    }
    await _localTogglePlayPause();
  }

  Future<void> _localTogglePlayPause() async {
    if (!_loaded) {
      Log.i('player', 'play pressed with nothing loaded, resuming saved track');
      await _resumeRestoredTrack();
      return;
    }
    if (_audioHandler.player.playing) {
      Log.i('player', 'pause');
      await _audioHandler.player.pause();
    } else {
      Log.i('player', 'play');
      unawaited(_audioHandler.player.play());
    }
    _pushSessionIfHosting();
    _pushNowPlayingIfActive();
  }

  Future<void> _resumeRestoredTrack() async {
    final track = _currentTrack;
    if (track == null) return;
    final resumeAt = _pendingResumePosition;
    await _tryStartTrack(track, startAt: resumeAt);
    notifyListeners();
  }

  Future<void> next({int skipAttempts = 0}) async {
    _crossfade.cancel();
    if (skipAttempts == 0) _endRepeatCount('skipped');
    _exitListenAlongIfActive();
    if (_isRemoteControlling) {
      if (skipAttempts > 0) return;
      await PlaybackSessionSyncService.sendCommand(RemoteCommandType.next);
      return;
    }
    if (skipAttempts == 0) unawaited(_recordPotentialSkip());
    Log.i('player', 'next pressed');
    await _localNext();
  }

  Future<void> _localNext() async {
    if (_queue.isEmpty) return;
    if (_queueIndex < _queue.length - 1) {
      _queueIndex++;
    } else if (_repeatMode == PlayerRepeatMode.all) {
      Log.i('player', 'end of queue, repeat all: starting over');
      _queueIndex = 0;
    } else {
      final appended = await _tryAppendAutoplayContinuation();
      Log.i('player', 'end of queue, autoplay appended songs: $appended');
      if (appended && _queueIndex < _queue.length - 1) {
        _queueIndex++;
      } else {
        Log.i('player', 'end of queue, nothing more to play');
        return;
      }
    }
    _currentTrack = _queue[_queueIndex];
    notifyListeners();
    final failedTitle = _currentTrack!.title;
    final started = await _tryStartTrack(_currentTrack!);
    notifyListeners();
    _persistSession();
    if (!started) {
      if (_driveRefusedLastStart) {
        _consecutiveStreamErrors = 0;
        playbackErrorMessage = _driveRefusedMessage;
        notifyListeners();
        return;
      }
      _consecutiveStreamErrors++;
      if (_consecutiveStreamErrors < _maxConsecutiveStreamErrors) {
        playbackErrorMessage = 'Couldn\'t play "$failedTitle" - skipped.';
        notifyListeners();
        await _localNext();
      } else {
        _consecutiveStreamErrors = 0;
        playbackErrorMessage =
            "Couldn't play several songs in a row, so playback stopped.";
        notifyListeners();
      }
    } else {
      _consecutiveStreamErrors = 0;
    }
  }

  Future<void> playFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;
    Log.i('player', 'play from queue index $index: ${_desc(_queue[index])}');
    _crossfade.cancel();
    if (!_isRemoteControlling) unawaited(_recordPotentialSkip());
    _exitRemoteControl();
    _exitListenAlongIfActive();
    _queueIndex = index;
    _currentTrack = _queue[index];
    notifyListeners();
    await _startCurrentIndexWithFallback();
    notifyListeners();
    _persistSession();
  }

  void playNext(Track track) {
    Log.i('queue', 'play next: ${_desc(track)}');
    _exitRemoteControl();
    _exitListenAlongIfActive();
    if (_currentTrack == null || _queue.isEmpty) {
      playQueue([track]);
      return;
    }
    final insertAt = (_queueIndex + 1).clamp(0, _queue.length);
    _queue = List<Track>.from(_queue)..insert(insertAt, track);
    notifyListeners();
    _prefetchUpcomingTracks();
  }

  void addToQueue(Track track) {
    Log.i('queue', 'add to queue: ${_desc(track)}');
    _exitRemoteControl();
    _exitListenAlongIfActive();
    if (_currentTrack == null || _queue.isEmpty) {
      playQueue([track]);
      return;
    }
    _queue = List<Track>.from(_queue)..add(track);
    notifyListeners();
    _prefetchUpcomingTracks();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    Log.i('queue', 'remove from queue: ${_desc(_queue[index])}');
    _queue = List<Track>.from(_queue)..removeAt(index);
    if (index < _queueIndex) {
      _queueIndex--;
    }
    notifyListeners();
    _prefetchUpcomingTracks();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex >= _queue.length) return;
    if (oldIndex == newIndex) return;
    Log.i('queue', 'reorder queue $oldIndex -> $newIndex');
    final updated = List<Track>.from(_queue);
    final track = updated.removeAt(oldIndex);
    updated.insert(newIndex, track);
    _queue = updated;
    if (oldIndex == _queueIndex) {
      _queueIndex = newIndex;
    } else if (oldIndex < _queueIndex && newIndex >= _queueIndex) {
      _queueIndex--;
    } else if (oldIndex > _queueIndex && newIndex <= _queueIndex) {
      _queueIndex++;
    }
    notifyListeners();
    _prefetchUpcomingTracks();
  }

  void clearQueue() {
    final current = _currentTrack;
    if (current == null) return;
    Log.i('queue', 'clear queue (${_queue.length} songs)');
    _exitListenAlongIfActive();
    _queue = [current];
    _originalQueue = [current];
    _queueIndex = 0;
    notifyListeners();
    _persistSession();
  }

  static const Duration _previousRestartThreshold = Duration(seconds: 3);

  bool get _pastPreviousRestartThreshold =>
      position > _previousRestartThreshold;

  Future<void> previous() async {
    _crossfade.cancel();
    _exitListenAlongIfActive();
    if (_isRemoteControlling) {
      await PlaybackSessionSyncService.sendCommand(RemoteCommandType.previous);
      return;
    }
    if (!_pastPreviousRestartThreshold) {
      unawaited(_recordPotentialSkip());
    }
    Log.i('player', 'previous pressed');
    await _localPrevious();
  }

  Future<void> _localPrevious() async {
    if (_queue.isEmpty) return;
    if (_pastPreviousRestartThreshold || _queueIndex <= 0) {
      seek(Duration.zero);
      return;
    }
    _queueIndex--;
    _currentTrack = _queue[_queueIndex];
    notifyListeners();
    await _tryStartTrack(_currentTrack!);
    notifyListeners();
    _persistSession();
  }

  Future<void> _replayCurrentTrack() async {
    final track = _currentTrack;
    if (track == null) return;
    final started = await _tryStartTrack(track);
    if (!started) await _localNext();
  }

  Future<void> dismissPlayback() async {
    Log.i('player', 'playback dismissed by user');
    _crossfade.cancel();
    _exitRemoteControl();
    _exitListenAlongIfActive();
    unawaited(ListenAlongService.clearNowPlaying());
    _finalizeActivePlay();
    _audioHandler.cancelPendingLoads();
    _isLoadingTrack = false;
    await _audioHandler.player.stop();
    _currentTrack = null;
    _queue = [];
    _originalQueue = [];
    _queueIndex = -1;
    _currentSourcePlaylist = null;
    _restoredSourcePlaylistId = null;
    suggestedRemovalTrack = null;
    suggestedRemovalPlaylist = null;
    _loaded = false;
    _pendingResumePosition = Duration.zero;
    _endHandled = false;
    _videoSurfaceHost = VideoSurfaceHost.none;
    notifyListeners();
    await PlaybackStateService.clear();
  }

  void toggleShuffle() {
    if (_isRemoteControlling) return;
    _exitListenAlongIfActive();
    _shuffle = !_shuffle;
    Log.i('player', 'shuffle ${_shuffle ? 'on' : 'off'}');

    if (_currentTrack != null && _originalQueue.isNotEmpty) {
      final current = _currentTrack!;
      if (_shuffle) {
        final rest = _originalQueue.where((t) => t.id != current.id).toList()
          ..shuffle();
        _queue = [current, ...rest];
        _queueIndex = 0;
      } else {
        _queue = List<Track>.from(_originalQueue);
        final restoredIndex = _queue.indexWhere((t) => t.id == current.id);
        _queueIndex = restoredIndex < 0 ? 0 : restoredIndex;
      }
    }

    notifyListeners();
    _prefetchUpcomingTracks();
    _pushSessionIfHosting();
  }

  void cycleRepeatMode() {
    if (_isRemoteControlling) return;
    _exitListenAlongIfActive();
    if (_repeatCountTotal != null) {
      _endRepeatCount('repeat button');
      notifyListeners();
      _pushSessionIfHosting();
      return;
    }
    _repeatMode = PlayerRepeatMode
        .values[(_repeatMode.index + 1) % PlayerRepeatMode.values.length];
    Log.i('player', 'repeat ${_repeatMode.name}');
    notifyListeners();
    _pushSessionIfHosting();
  }

  void setVolume(double value) {
    if (_isRemoteControlling) {
      _sendVolumeCommandThrottled(value.clamp(0.0, 1.0));
      return;
    }
    _localSetVolume(value);
  }

  void _sendVolumeCommandThrottled(double value) {
    _pendingVolumeCommandValue = value;
    if (_volumeCommandThrottle != null) return;
    PlaybackSessionSyncService.sendCommand(
      RemoteCommandType.setVolume,
      value: value,
    );
    _volumeCommandThrottle = Timer(const Duration(milliseconds: 150), () {
      _volumeCommandThrottle = null;
      final pending = _pendingVolumeCommandValue;
      if (pending != null) {
        _pendingVolumeCommandValue = null;
        _sendVolumeCommandThrottled(pending);
      }
    });
  }

  void _localSetVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    _audioHandler.player.setVolume(_volume);
    notifyListeners();
    PlaybackStateService.saveVolume(_volume);
    _pushSessionIfHosting();
  }

  void seek(Duration position) {
    if (_isRemoteControlling) return;
    _crossfade.cancel();
    _exitListenAlongIfActive();
    final clamped = _clampToTrim(position);
    Log.i('player', 'seek to ${clamped.inSeconds}s');
    _audioHandler.player.seek(clamped);
    if (!_loaded) _pendingResumePosition = clamped;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _finalizeActivePlay();
    _crossfade.dispose();
    _playerStateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _errorSub?.cancel();
    _remoteSessionSub?.cancel();
    _incomingCommandsSub?.cancel();
    _sessionHeartbeat?.cancel();
    _nowPlayingHeartbeat?.cancel();
    _volumeCommandThrottle?.cancel();
    _sleepTimer?.cancel();
    _listenAlongSub?.cancel();
    unawaited(ListenAlongService.clearNowPlaying());
    super.dispose();
  }
}

String _desc(Track track) => '"${track.title}" [${track.videoId ?? track.id}]';
