import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:phamijam/services/youtube_embed_engine.dart';

class PlaybackOutput {
  PlaybackOutput(this._audio, this._embed) {
    _subscriptions.addAll([
      _audio.playerStateStream.listen((state) {
        if (!_embedActive) _state.add(state);
      }),
      _audio.positionStream.listen((value) {
        if (!_embedActive) _position.add(value);
      }),
      _audio.durationStream.listen((value) {
        if (!_embedActive) _duration.add(value);
      }),
      _audio.playbackEventStream.listen(
        (_) {},
        onError: (Object error, StackTrace _) {
          if (!_embedActive) _errors.add(error);
        },
      ),
    ]);
    final embed = _embed;
    if (embed != null) {
      _subscriptions.addAll([
        embed.playerStateStream.listen((state) {
          if (_embedActive) _state.add(state);
        }),
        embed.positionStream.listen((value) {
          if (_embedActive) _position.add(value);
        }),
        embed.durationStream.listen((value) {
          if (_embedActive) _duration.add(value);
        }),
        embed.errorStream.listen((error) {
          if (_embedActive) _errors.add(error);
        }),
      ]);
    }
  }

  final AudioPlayer _audio;
  final YouTubeEmbedEngine? _embed;
  bool _embedActive = false;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  final _state = StreamController<PlayerState>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _errors = StreamController<Object>.broadcast();

  Stream<PlayerState> get playerStateStream => _state.stream;
  Stream<Duration> get positionStream => _position.stream;
  Stream<Duration?> get durationStream => _duration.stream;

  Stream<Object> get errorStream => _errors.stream;

  bool get usingEmbed => _embedActive;

  bool get playing => _embedActive ? _embed!.playing : _audio.playing;
  PlayerState get playerState =>
      _embedActive ? _embed!.playerState : _audio.playerState;
  Duration get position => _embedActive ? _embed!.position : _audio.position;
  Duration? get duration => _embedActive ? _embed!.duration : _audio.duration;
  Duration get bufferedPosition =>
      _embedActive ? _embed!.position : _audio.bufferedPosition;
  double get speed => _embedActive ? 1.0 : _audio.speed;

  Future<void> useEmbed(bool value) async {
    final embed = _embed;
    if (value && embed == null) {
      throw StateError('YouTube embedded player is not available');
    }
    if (value == _embedActive) return;
    _embedActive = value;
    if (value) {
      await _audio.stop();
    } else {
      await embed!.stop();
    }
    _state.add(playerState);
    _position.add(position);
    _duration.add(duration);
  }

  Future<void> play() => _embedActive ? _embed!.play() : _audio.play();
  Future<void> pause() => _embedActive ? _embed!.pause() : _audio.pause();
  Future<void> seek(Duration position) =>
      _embedActive ? _embed!.seek(position) : _audio.seek(position);
  Future<void> stop() => _embedActive ? _embed!.stop() : _audio.stop();
  Future<void> setVolume(double volume) async {
    await _audio.setVolume(volume);
    await _embed?.setVolume(volume);
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _state.close();
    await _position.close();
    await _duration.close();
    await _errors.close();
  }
}
