import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/natural_voice.dart';
import 'package:second_chance/voice_engine.dart';

/// Stands in for the voice model and the loudspeaker.
class FakeVoice extends NaturalVoice {
  final log = <String>[];
  final playing = <String, Completer<void>>{};
  final bool works;
  FakeVoice({this.works = true});

  @override
  Future<String?> prepare(String text, {required String voiceId, double speed = 1}) async {
    log.add('prepare $text');
    return works ? text : null;
  }

  @override
  Future<void> play(String wav) {
    log.add('play $wav');
    return (playing[wav] = Completer<void>()).future;
  }

  @override
  Future<void> stop() async {
    for (final p in playing.values) {
      if (!p.isCompleted) p.complete();
    }
  }
}

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  void phoneVoice(Future<Object?>? Function(MethodCall) answer) =>
      messenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), answer);
  Future<void> settle() => Future.delayed(const Duration(milliseconds: 20));

  test('the next sentence is ready before the current one ends', () async {
    final fake = FakeVoice();
    final voice = CompanionVoice(natural: fake);
    voice.speak('One.');
    final last = voice.speak('Two.');
    await settle();
    expect(fake.log, containsAll(['prepare One.', 'play One.', 'prepare Two.']));
    expect(fake.log, isNot(contains('play Two.')));
    expect(voice.talking, isTrue);
    var widest = 0.0;
    for (var i = 0; i < 40; i++) {
      widest = max(widest, voice.mouth.open);
      await settle();
    }
    expect(widest, greaterThan(0.3), reason: 'the lips move while there is sound');
    fake.playing['One.']!.complete();
    await settle();
    expect(fake.log.last, 'play Two.');
    fake.playing['Two.']!.complete();
    await last;
    expect(voice.talking, isFalse);
    expect(voice.mouth.open, 0);
  });

  test('an interruption drops the rest of the reply, not the next one', () async {
    phoneVoice((_) async => 1);
    final fake = FakeVoice();
    final voice = CompanionVoice(natural: fake);
    voice.speak('One.');
    voice.speak('Two.');
    await settle();
    await voice.stop();
    voice.speak('Three.');
    await settle();
    expect(fake.log, isNot(contains('play Two.')));
    expect(fake.log.last, 'play Three.');
  });

  test('the phone voice speaks, and speaks again after being interrupted', () async {
    final said = <String>[];
    final started = Completer<void>();
    phoneVoice((call) {
      if (call.method != 'speak') return Future.value(1);
      said.add('${call.arguments is Map ? call.arguments['text'] : call.arguments}');
      if (said.length > 1) return Future.value(1);
      started.complete();
      // Android never answers a speak call that was stopped halfway.
      return Completer<Object?>().future;
    });
    final voice = CompanionVoice(natural: FakeVoice(works: false));
    final first = voice.speak('a long story');
    await started.future;
    voice.stop();
    await first.timeout(const Duration(seconds: 2));
    await voice.speak('I am listening').timeout(const Duration(seconds: 2));
    expect(said, ['a long story', 'I am listening']);
  });
}
