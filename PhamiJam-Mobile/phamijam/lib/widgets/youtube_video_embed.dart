import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/providers/player_provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

class YouTubeVideoEmbed extends StatefulWidget {
  const YouTubeVideoEmbed({
    super.key,
    required this.player,
    required this.videoId,
    required this.onUnavailable,
  });

  final PlayerProvider player;
  final String videoId;

  final void Function(String videoId) onUnavailable;

  @override
  State<YouTubeVideoEmbed> createState() => _YouTubeVideoEmbedState();
}

class _YouTubeVideoEmbedState extends State<YouTubeVideoEmbed> {
  static const String _origin = 'https://phamishan.phamijam';
  static const String _channel = 'PhamiJamVideo';
  static const Duration _startTimeout = Duration(seconds: 15);
  static const double _driftTolerance = 1.0;
  static const Duration _minSeekGap = Duration(seconds: 3);
  static const Duration _commandGap = Duration(seconds: 2);

  late final WebViewController _controller;
  bool _ready = false;
  bool _started = false;
  String? _loadedId;
  int _ytState = -1;
  bool? _sentPlaying;
  DateTime _lastCommandAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _startTimer;

  @override
  void initState() {
    super.initState();
    _controller = _createController();
    widget.player.addListener(_onPlayerChanged);
  }

  @override
  void didUpdateWidget(covariant YouTubeVideoEmbed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerChanged);
      widget.player.addListener(_onPlayerChanged);
    }
    if (oldWidget.videoId != widget.videoId) _loadCurrent();
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    widget.player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  WebViewController _createController() {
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
            return NavigationDecision.prevent;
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
    unawaited(controller.loadHtmlString(_page, baseUrl: '$_origin/'));
    return controller;
  }

  void _onMessage(String raw) {
    if (!mounted) return;
    final Map<String, dynamic> message;
    try {
      message = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (message['t']) {
      case 'ready':
        _ready = true;
        _loadCurrent();
      case 'state':
        _ytState = (message['s'] as num?)?.toInt() ?? -1;
        if (_ytState == 1 && !_started) {
          _started = true;
          _startTimer?.cancel();
          Log.i('video', 'YouTube player showing ${widget.videoId}');
        }
        _syncPlayPause(force: true);
      case 'time':
        _ytState = (message['s'] as num?)?.toInt() ?? _ytState;
        _syncPosition((message['time'] as num?)?.toDouble() ?? 0);
      case 'error':
        final code = message['code'];
        Log.w('video', 'YouTube player error $code for ${widget.videoId}');
        _giveUp();
      case 'log':
        Log.i('video', '${message['msg']}');
    }
  }

  void _loadCurrent() {
    if (!_ready) return;
    final id = widget.videoId;
    if (id == _loadedId) return;
    _loadedId = id;
    _started = false;
    _ytState = -1;
    _sentPlaying = widget.player.isPlaying;
    _lastCommandAt = DateTime.now();
    final start = widget.player.position.inMilliseconds / 1000;
    unawaited(
      _run('pv.load(${jsonEncode(id)}, $start, ${widget.player.isPlaying})'),
    );
    _startTimer?.cancel();
    _startTimer = Timer(_startTimeout, () {
      if (!_started && widget.player.isPlaying) {
        Log.w('video', 'YouTube player did not start ${widget.videoId}');
        _giveUp();
      }
    });
  }

  void _giveUp() {
    _startTimer?.cancel();
    if (mounted) widget.onUnavailable(widget.videoId);
  }

  void _onPlayerChanged() {
    if (!_ready || _loadedId != widget.videoId) return;
    _syncPlayPause();
  }

  void _syncPlayPause({bool force = false}) {
    if (!_ready || _loadedId != widget.videoId) return;
    if (_ytState == 0) return;
    final want = widget.player.isPlaying;
    final ytPlaying = _ytState == 1 || _ytState == 3;
    if (want == ytPlaying && _sentPlaying == want) return;
    final now = DateTime.now();
    if (!force &&
        _sentPlaying == want &&
        now.difference(_lastCommandAt) < _commandGap) {
      return;
    }
    if (want == ytPlaying) {
      _sentPlaying = want;
      return;
    }
    _sentPlaying = want;
    _lastCommandAt = now;
    if (want) {
      final at = widget.player.position.inMilliseconds / 1000;
      unawaited(_run('pv.seek($at); pv.play()'));
    } else {
      unawaited(_run('pv.pause()'));
    }
  }

  void _syncPosition(double videoSeconds) {
    if (!widget.player.isPlaying) return;
    final audioSeconds = widget.player.position.inMilliseconds / 1000;
    if ((videoSeconds - audioSeconds).abs() <= _driftTolerance) return;
    final now = DateTime.now();
    if (now.difference(_lastSeekAt) < _minSeekGap) return;
    _lastSeekAt = now;
    unawaited(_run('pv.seek(${audioSeconds + 0.3})'));
  }

  Future<void> _run(String js) async {
    try {
      await _controller.runJavaScript(js);
    } catch (error) {
      Log.w('video', 'YouTube player call failed', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: IgnorePointer(child: WebViewWidget(controller: _controller)),
    );
  }

  static const String _page =
      '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>
html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#000}
#wrap{position:absolute;top:0;left:0;width:1920px;height:1080px;transform-origin:0 0}
#player{width:1920px;height:1080px}
</style>
</head>
<body>
<div id="wrap"><div id="player"></div></div>
<script>
(function () {
  var player = null, ready = false, state = -1;
  function send(o) { try { $_channel.postMessage(JSON.stringify(o)); } catch (e) {} }
  function time() { try { return player.getCurrentTime() || 0; } catch (e) { return 0; } }
  function fit() {
    var w = window.innerWidth, h = window.innerHeight;
    var s = Math.min(w / 1920, h / 1080);
    var x = (w - 1920 * s) / 2, y = (h - 1080 * s) / 2;
    document.getElementById('wrap').style.transform =
      'translate(' + x + 'px,' + y + 'px) scale(' + s + ')';
  }
  window.addEventListener('resize', fit);
  fit();

  window.pv = {
    load: function (id, start, play) {
      state = -1;
      var args = { videoId: id, startSeconds: start };
      if (play) { player.loadVideoById(args); } else { player.cueVideoById(args); }
      player.mute();
    },
    play: function () { player.mute(); player.playVideo(); },
    pause: function () { player.pauseVideo(); },
    seek: function (s) { player.seekTo(s, true); }
  };

  window.onYouTubeIframeAPIReady = function () {
    player = new YT.Player('player', {
      width: 1920,
      height: 1080,
      host: 'https://www.youtube.com',
      playerVars: {
        playsinline: 1, controls: 0, disablekb: 1, fs: 0, rel: 0, mute: 1,
        iv_load_policy: 3, enablejsapi: 1, origin: '$_origin'
      },
      events: {
        onReady: function () { ready = true; player.mute(); send({ t: 'ready' }); },
        onStateChange: function (e) { state = e.data; send({ t: 'state', s: state }); },
        onError: function (e) { send({ t: 'error', code: e.data }); }
      }
    });
    setInterval(function () {
      if (ready && state === 1) { send({ t: 'time', s: state, time: time() }); }
    }, 1000);
  };

  var tag = document.createElement('script');
  tag.src = 'https://www.youtube.com/iframe_api';
  tag.onerror = function () { send({ t: 'error', code: 'script' }); };
  document.head.appendChild(tag);
})();
</script>
</body>
</html>
''';
}
