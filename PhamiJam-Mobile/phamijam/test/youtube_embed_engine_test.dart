import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;
import 'package:phamijam/services/youtube_embed_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late YouTubeEmbedEngine engine;
  late List<PlayerState> states;
  late List<Object> errors;

  void send(Map<String, Object?> message) =>
      engine.handlePageMessage(jsonEncode({'seq': 0, ...message}));

  setUp(() {
    engine = YouTubeEmbedEngine();
    states = [];
    errors = [];
    engine.playerStateStream.listen(states.add);
    engine.errorStream.listen(errors.add);
  });

  tearDown(() => engine.dispose());

  test('playing report sets state, position and duration', () async {
    send({'t': 'state', 's': 1, 'time': 12.5, 'dur': 200, 'want': true});
    await pumpEventQueue();

    expect(engine.playing, isTrue);
    expect(engine.processingState, ProcessingState.ready);
    expect(engine.duration, const Duration(seconds: 200));
    expect(engine.position.inMilliseconds, inInclusiveRange(12500, 12700));
    expect(states.last.playing, isTrue);
  });

  test('pause the page decided on shows as paused and stops the clock', () {
    send({'t': 'state', 's': 1, 'time': 30, 'dur': 200, 'want': true});
    send({'t': 'state', 's': 2, 'time': 31, 'dur': 200, 'want': false});

    expect(engine.playing, isFalse);
    expect(engine.processingState, ProcessingState.ready);
    expect(engine.position, const Duration(seconds: 31));
  });

  test('a pause the page is still resuming keeps showing as playing', () {
    send({'t': 'state', 's': 1, 'time': 30, 'dur': 200, 'want': true});
    send({'t': 'state', 's': 2, 'time': 30, 'dur': 200, 'want': true});

    expect(engine.playing, isTrue);
    expect(engine.position, const Duration(seconds: 30));
  });

  test('end of video reports completed', () {
    send({'t': 'state', 's': 0, 'time': 200, 'dur': 200, 'want': true});

    expect(engine.processingState, ProcessingState.completed);
  });

  test('embedding-disabled error is reported as unplayable', () async {
    send({'t': 'error', 'code': 150});
    await pumpEventQueue();

    expect(engine.playing, isFalse);
    expect(errors, hasLength(1));
    expect(errors.single.toString(), contains('is unplayable'));
  });

  test('reports about a replaced video are ignored', () {
    engine.handlePageMessage(
      jsonEncode({
        't': 'state',
        'seq': 7,
        's': 1,
        'time': 99,
        'dur': 300,
        'want': true,
      }),
    );

    expect(engine.playing, isFalse);
    expect(engine.duration, isNull);
  });
}
