import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;
import 'package:phamijam/services/log_service.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

class YouTubeEmbedException implements Exception {
  const YouTubeEmbedException(this.videoId, this.code);

  final String videoId;
  final int code;

  @override
  String toString() => switch (code) {
    2 => 'YouTube rejected the video id $videoId (error 2)',
    5 => 'YouTube could not play $videoId in its web player (error 5)',
    100 => 'Video $videoId is unplayable: removed or private (error 100)',
    101 || 150 => 'Video $videoId is unplayable in other apps (error $code)',
    _ => 'YouTube player error $code for $videoId',
  };
}

class YouTubeEmbedEngine with WidgetsBindingObserver {
  YouTubeEmbedEngine() {
    WidgetsBinding.instance.addObserver(this);
  }

  static const String _origin = 'https://phamishan.phamijam';
  static const String _channel = 'PhamiJamBridge';
  static const Duration _readyTimeout = Duration(seconds: 20);
  static const Duration _loadTimeout = Duration(seconds: 20);
  static const MethodChannel _backgroundChannel = MethodChannel(
    'phamijam/background',
  );

  final ValueNotifier<bool> isCreated = ValueNotifier(false);
  final ValueNotifier<bool> hasVideo = ValueNotifier(false);
  final LayerLink slotLink = LayerLink();
  final ValueNotifier<Size?> slotSize = ValueNotifier(null);
  final ValueNotifier<bool> slotVisible = ValueNotifier(false);
  Object? _slotOwner;

  WebViewController? _controller;
  WebViewController? get controller => _controller;
  Completer<void> _ready = Completer<void>();

  final _stateController = StreamController<PlayerState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _errorController = StreamController<Object>.broadcast();

  Stream<PlayerState> get playerStateStream => _stateController.stream;
  Stream<Duration> get positionStream => _positionController.stream;
  Stream<Duration?> get durationStream => _durationController.stream;
  Stream<Object> get errorStream => _errorController.stream;

  String? _videoId;
  int _seq = 0;
  bool _wantPlaying = false;
  int _ytState = -1;
  ProcessingState _processing = ProcessingState.idle;
  Duration _reportedPosition = Duration.zero;
  DateTime _reportedAt = DateTime.now();
  Duration? _duration;
  Completer<void>? _pendingLoad;
  bool _pendingAutoPlay = true;
  Timer? _ticker;
  int _ticks = 0;
  bool _inBackground = false;
  final List<Timer> _resumeTimers = [];
  Timer? _playWatchdog;

  bool get playing => _wantPlaying;
  ProcessingState get processingState => _processing;
  PlayerState get playerState => PlayerState(_wantPlaying, _processing);
  Duration? get duration => _duration;

  Duration get position {
    var value = _reportedPosition;
    if (_wantPlaying && _ytState == 1) {
      value += DateTime.now().difference(_reportedAt);
    }
    final total = _duration;
    if (total != null && value > total) value = total;
    return value;
  }

  Future<void> load(
    String videoId, {
    Duration startAt = Duration.zero,
    bool autoPlay = true,
  }) async {
    await _ensureReady();
    final seq = ++_seq;
    final previous = _pendingLoad;
    if (previous != null && !previous.isCompleted) previous.complete();

    _videoId = videoId;
    _duration = null;
    _durationController.add(null);
    _reportedPosition = startAt;
    _reportedAt = DateTime.now();
    _wantPlaying = autoPlay;
    _ytState = -1;
    _processing = ProcessingState.loading;
    _pendingAutoPlay = autoPlay;
    hasVideo.value = true;
    _holdBackground();
    final completer = Completer<void>();
    _pendingLoad = completer;
    _emitState();

    Log.i('embed', 'loading $videoId at ${startAt.inSeconds}s');
    await _run(
      'pj.load(${jsonEncode(videoId)}, ${startAt.inMilliseconds / 1000}, '
      '$autoPlay, $seq)',
    );
    try {
      await completer.future.timeout(_loadTimeout);
    } on TimeoutException {
      if (identical(_pendingLoad, completer)) _pendingLoad = null;
      if (seq == _seq) {
        _wantPlaying = false;
        _processing = ProcessingState.idle;
        _emitState();
      }
      throw TimeoutException('YouTube player did not start $videoId');
    }
  }

  Future<void> play() async {
    if (_videoId == null) return;
    _wantPlaying = true;
    _emitState();
    await _run('pj.play()');
    if (_inBackground) _watchBackgroundPlay();
  }

  Future<void> pause() async {
    _freezePosition();
    _wantPlaying = false;
    _cancelResumeChecks();
    _emitState();
    await _run('pj.pause()');
  }

  Future<void> seek(Duration target) async {
    _reportedPosition = target;
    _reportedAt = DateTime.now();
    _positionController.add(target);
    await _run('pj.seek(${target.inMilliseconds / 1000})');
  }

  Future<void> stop() async {
    _freezePosition();
    _wantPlaying = false;
    _videoId = null;
    _processing = ProcessingState.idle;
    hasVideo.value = false;
    final pending = _pendingLoad;
    _pendingLoad = null;
    if (pending != null && !pending.isCompleted) pending.complete();
    _cancelResumeChecks();
    _emitState();
    if (_controller != null && _ready.isCompleted) await _run('pj.stop()');
  }

  Future<void> setVolume(double volume) async {
    if (_controller == null || !_ready.isCompleted) return;
    await _run('pj.volume(${(volume.clamp(0.0, 1.0) * 100).round()})');
  }

  void attachSlot(Object owner, Size size, {required bool visible}) {
    _slotOwner = owner;
    if (slotSize.value != size) slotSize.value = size;
    slotVisible.value = visible;
  }

  void detachSlot(Object owner) {
    if (!identical(_slotOwner, owner)) return;
    _slotOwner = null;
    slotSize.value = null;
    slotVisible.value = false;
  }

  Future<void> _ensureReady() async {
    if (_controller == null) _createController();
    if (_ready.isCompleted) return;
    try {
      await _ready.future.timeout(_readyTimeout);
    } on TimeoutException {
      Log.w('embed', 'YouTube player page did not start, reloading it');
      _reloadPage();
      rethrow;
    }
  }

  void _createController() {
    PlatformWebViewControllerCreationParams params =
        const PlatformWebViewControllerCreationParams();
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    }
    final controller = WebViewController.fromPlatformCreationParams(params);
    unawaited(controller.setJavaScriptMode(JavaScriptMode.unrestricted));
    unawaited(controller.setBackgroundColor(Colors.black));
    unawaited(
      controller.addJavaScriptChannel(
        _channel,
        onMessageReceived: (message) => _onMessage(message.message),
      ),
    );
    unawaited(
      controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (!request.isMainFrame ||
                request.url.startsWith(_origin) ||
                request.url.startsWith('about:')) {
              return NavigationDecision.navigate;
            }
            Log.i('embed', 'blocked the player page from leaving the app');
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.errorType ==
                WebResourceErrorType.webContentProcessTerminated) {
              _handlePageCrash();
            }
          },
        ),
      ),
    );
    final platform = controller.platform;
    if (platform is WebKitWebViewController) {
      unawaited(platform.setInspectable(kDebugMode));
      unawaited(platform.setAllowsBackForwardNavigationGestures(false));
    }
    if (platform is AndroidWebViewController) {
      unawaited(platform.setMediaPlaybackRequiresUserGesture(false));
    }
    _controller = controller;
    Log.i('embed', 'starting the YouTube player page');
    unawaited(controller.loadHtmlString(_playerPage, baseUrl: '$_origin/'));
    isCreated.value = true;
  }

  void _reloadPage() {
    final controller = _controller;
    if (controller == null) return;
    if (_ready.isCompleted) _ready = Completer<void>();
    unawaited(controller.loadHtmlString(_playerPage, baseUrl: '$_origin/'));
  }

  void _handlePageCrash() {
    Log.w('embed', 'YouTube player page process ended, reloading');
    final hadVideo = _videoId != null;
    final pending = _pendingLoad;
    _pendingLoad = null;
    _ytState = -1;
    _reloadPage();
    const error = YouTubeEmbedException('', -2);
    if (pending != null && !pending.isCompleted) {
      pending.completeError(error);
    } else if (hadVideo && _wantPlaying) {
      _errorController.add(error);
    }
  }

  Future<void> _run(String script) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.runJavaScript(script);
    } catch (error) {
      Log.w('embed', 'player command failed: $script', error);
    }
  }

  @visibleForTesting
  void handlePageMessage(String raw) => _onMessage(raw);

  void _onMessage(String raw) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final type = data['t'];
    if (type == 'ready') {
      Log.i('embed', 'YouTube player ready');
      if (!_ready.isCompleted) _ready.complete();
      return;
    }
    if (type == 'log') {
      Log.i('embed', '${data['msg']}');
      return;
    }

    final seq = data['seq'];
    if (seq is int && seq != _seq) return;

    switch (type) {
      case 'state':
        _applyReport(data);
        _applyState((data['s'] as num?)?.toInt() ?? -1);
      case 'time':
        _applyReport(data);
        _positionController.add(position);
      case 'error':
        _applyError((data['code'] as num?)?.toInt() ?? -1);
    }
  }

  void _applyReport(Map<String, dynamic> data) {
    final time = data['time'];
    if (time is num) {
      _reportedPosition = Duration(milliseconds: (time * 1000).round());
      _reportedAt = DateTime.now();
    }
    final total = data['dur'];
    if (total is num && total > 0) {
      final value = Duration(milliseconds: (total * 1000).round());
      if (value != _duration) {
        _duration = value;
        _durationController.add(value);
      }
    }
    final want = data['want'];
    if (want is bool) _wantPlaying = want;
  }

  void _applyState(int state) {
    _ytState = state;
    switch (state) {
      case -1:
        _processing = ProcessingState.loading;
      case 3:
        _processing = ProcessingState.buffering;
      case 1:
        _processing = ProcessingState.ready;
        _playWatchdog?.cancel();
        _completeLoad();
      case 2:
        _processing = ProcessingState.ready;
        if (!_pendingAutoPlay) _completeLoad();
      case 5:
        _processing = ProcessingState.ready;
        if (_pendingAutoPlay) {
          unawaited(_run('pj.play()'));
        } else {
          _completeLoad();
        }
      case 0:
        _processing = ProcessingState.completed;
        _holdBackground();
    }
    _emitState();
  }

  void _applyError(int code) {
    final error = YouTubeEmbedException(_videoId ?? '', code);
    Log.w('embed', 'player error', error);
    _holdBackground();
    _wantPlaying = false;
    _emitState();
    final pending = _pendingLoad;
    _pendingLoad = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(error);
    } else {
      _errorController.add(error);
    }
  }

  void _completeLoad() {
    final pending = _pendingLoad;
    _pendingLoad = null;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  void _freezePosition() {
    _reportedPosition = position;
    _reportedAt = DateTime.now();
  }

  void _emitState() {
    _stateController.add(playerState);
    _positionController.add(position);
    _updateTicker();
  }

  void _updateTicker() {
    final running = _wantPlaying && _ytState == 1;
    if (!running) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      _positionController.add(position);
      if (++_ticks % 20 == 0) unawaited(_run('pj.sync()'));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_inBackground) return;
      _inBackground = false;
      _cancelResumeChecks();
      _playWatchdog?.cancel();
      if (_ready.isCompleted) unawaited(_run('pj.setBackground(false)'));
      return;
    }
    final background =
        state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    if (!background || _inBackground) return;
    _inBackground = true;
    if (!_ready.isCompleted) return;
    unawaited(_run('pj.setBackground(true)'));
    _scheduleResumeChecks();
  }

  void _scheduleResumeChecks() {
    _cancelResumeChecks();
    if (!_wantPlaying || _videoId == null) return;
    const checks = [250, 700, 1500, 3000, 5000, 7500, 9500];
    for (var i = 0; i < checks.length; i++) {
      final isLast = i == checks.length - 1;
      _resumeTimers.add(
        Timer(Duration(milliseconds: checks[i]), () {
          if (!_inBackground || !_wantPlaying || _videoId == null) return;
          unawaited(_run('pj.ensurePlaying($isLast)'));
        }),
      );
    }
  }

  void _cancelResumeChecks() {
    for (final timer in _resumeTimers) {
      timer.cancel();
    }
    _resumeTimers.clear();
  }

  void _holdBackground() {
    if (!_inBackground || defaultTargetPlatform != TargetPlatform.iOS) return;
    unawaited(
      _backgroundChannel.invokeMethod<void>('hold', 20).catchError((
        Object error,
      ) {
        Log.w('embed', 'could not ask iOS for background time', error);
      }),
    );
  }

  void _watchBackgroundPlay() {
    _playWatchdog?.cancel();
    _playWatchdog = Timer(const Duration(seconds: 4), () {
      if (!_inBackground || !_wantPlaying) return;
      if (_ytState == 1 || _ytState == 3) return;
      Log.w('embed', 'iOS did not allow starting playback in the background');
      _freezePosition();
      _wantPlaying = false;
      unawaited(_run('pj.pause()'));
      _emitState();
    });
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _playWatchdog?.cancel();
    _cancelResumeChecks();
    _stateController.close();
    _positionController.close();
    _durationController.close();
    _errorController.close();
  }

  static const String _playerPage =
      '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>
html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#000}
#player{position:absolute;top:0;left:0;width:100%;height:100%}
</style>
</head>
<body>
<div id="player"></div>
<script>
(function () {
  var player = null, ready = false, want = false, background = false;
  var state = -1, seq = 0, tries = 0, pauseTimer = null, volume = 100;
  var hiddenAt = 0;

  function send(o) { try { $_channel.postMessage(JSON.stringify(o)); } catch (e) {} }
  function time() { try { return player.getCurrentTime() || 0; } catch (e) { return 0; } }
  function total() { try { return player.getDuration() || 0; } catch (e) { return 0; } }
  function report(type) {
    send({ t: type, s: state, time: time(), dur: total(), want: want, seq: seq });
  }
  function hidden() { return background || document.visibilityState === 'hidden'; }
  function markHidden() { if (!hiddenAt) { hiddenAt = Date.now(); } }
  // WebKit pauses the player right as the app leaves the screen; that pause
  // is undone. A pause later on comes from a call, Siri or another app
  // starting audio, and fighting it would take the audio back from them.
  function justHidden() { return hidden() && hiddenAt > 0 && Date.now() - hiddenAt < 10000; }
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'hidden') { markHidden(); }
    else if (!background) { hiddenAt = 0; }
  });
  function resume() {
    if (tries >= 4) {
      want = false;
      send({ t: 'log', msg: 'gave up resuming after ' + tries + ' tries' });
      return false;
    }
    tries++;
    send({ t: 'log', msg: 'system paused the player, resuming (try ' + tries + ')' });
    player.playVideo();
    return true;
  }

  window.pj = {
    load: function (id, start, autoplay, s) {
      seq = s; want = !!autoplay; tries = 0; state = -1;
      clearTimeout(pauseTimer);
      var args = { videoId: id, startSeconds: start };
      if (autoplay) { player.loadVideoById(args); } else { player.cueVideoById(args); }
      player.setVolume(volume);
    },
    play: function () { want = true; tries = 0; player.playVideo(); },
    pause: function () { want = false; clearTimeout(pauseTimer); player.pauseVideo(); },
    seek: function (s) { player.seekTo(s, true); },
    stop: function () { want = false; clearTimeout(pauseTimer); player.stopVideo(); },
    volume: function (v) { volume = v; if (player) { player.setVolume(v); } },
    setBackground: function (b) {
      background = b;
      if (b) { markHidden(); } else { hiddenAt = 0; tries = 0; }
    },
    ensurePlaying: function (last) {
      if (!want || !player) { return; }
      var st = player.getPlayerState();
      if (st === 1 || st === 3 || st === 0) { return; }
      if (last) {
        want = false; state = st;
        send({ t: 'log', msg: 'still not playing after the app left the screen' });
        report('state');
        return;
      }
      player.playVideo();
    },
    sync: function () { if (player) { report('time'); } }
  };

  window.onYouTubeIframeAPIReady = function () {
    player = new YT.Player('player', {
      width: '100%',
      height: '100%',
      host: 'https://www.youtube.com',
      playerVars: {
        playsinline: 1, controls: 0, disablekb: 1, fs: 0, rel: 0,
        iv_load_policy: 3, enablejsapi: 1, origin: '$_origin'
      },
      events: {
        onReady: function () { ready = true; send({ t: 'ready' }); },
        onStateChange: function (e) {
          state = e.data;
          if (state === 1) {
            want = true; clearTimeout(pauseTimer);
            if (!hidden()) { tries = 0; }
          }
          if (state === 2 && want) {
            if (justHidden()) {
              if (resume()) { return; }
            } else if (hidden()) {
              want = false;
            } else {
              // A pause nobody asked for. If the app is on its way to the
              // background it is WebKit's, so wait a moment before deciding.
              clearTimeout(pauseTimer);
              pauseTimer = setTimeout(function () {
                if (!want || player.getPlayerState() !== 2) { return; }
                if (justHidden() && resume()) { return; }
                want = false; state = 2; report('state');
              }, 800);
            }
          }
          report('state');
        },
        onError: function (e) { want = false; send({ t: 'error', code: e.data, seq: seq }); }
      }
    });
    setInterval(function () { if (ready && state === 1) { report('time'); } }, 1000);
  };

  var tag = document.createElement('script');
  tag.src = 'https://www.youtube.com/iframe_api';
  tag.onerror = function () { send({ t: 'log', msg: 'could not load the YouTube player script' }); };
  document.head.appendChild(tag);
})();
</script>
</body>
</html>
''';
}

class YouTubeEmbedHost extends StatelessWidget {
  const YouTubeEmbedHost({
    super.key,
    required this.engine,
    required this.child,
  });

  final YouTubeEmbedEngine engine;
  final Widget child;

  static const Size _parkedSize = Size(320, 180);
  static const double _parkedOpacity = 0.01;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        engine.isCreated,
        engine.slotSize,
        engine.slotVisible,
      ]),
      builder: (context, _) {
        final controller = engine.controller;
        final slotSize = engine.slotSize.value;
        final showing = slotSize != null && engine.slotVisible.value;
        return Stack(
          fit: StackFit.expand,
          textDirection: TextDirection.ltr,
          children: [
            KeyedSubtree(key: const ValueKey('app'), child: child),
            if (engine.isCreated.value && controller != null)
              Positioned(
                key: const ValueKey('youtube-embed'),
                left: 0,
                bottom: 0,
                child: CompositedTransformFollower(
                  link: engine.slotLink,
                  showWhenUnlinked: true,
                  child: Opacity(
                    opacity: showing ? 1 : _parkedOpacity,
                    child: SizedBox.fromSize(
                      size: slotSize ?? _parkedSize,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(showing ? 16 : 0),
                        child: IgnorePointer(
                          child: WebViewWidget(controller: controller),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class YouTubeEmbedSlot extends StatefulWidget {
  const YouTubeEmbedSlot({super.key, required this.engine});

  final YouTubeEmbedEngine engine;

  @override
  State<YouTubeEmbedSlot> createState() => _YouTubeEmbedSlotState();
}

class _YouTubeEmbedSlotState extends State<YouTubeEmbedSlot> {
  @override
  void dispose() {
    final engine = widget.engine;
    final owner = this;
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => engine.detachSlot(owner),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTopRoute = ModalRoute.of(context)?.isCurrent ?? true;
    return CompositedTransformTarget(
      link: widget.engine.slotLink,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          SchedulerBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              widget.engine.attachSlot(this, size, visible: isTopRoute);
            }
          });
          return const SizedBox.expand();
        },
      ),
    );
  }
}
