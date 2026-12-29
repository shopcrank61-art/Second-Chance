import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/voice_engine.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test('the coach can speak again after being interrupted', () async {
    final said = <String>[];
    final started = Completer<void>();
    void mock(String channel, Future<Object?>? Function(MethodCall) answer) =>
        messenger.setMockMethodCallHandler(MethodChannel(channel), answer);
    mock('plugins.flutter.io/path_provider', (_) async => Directory.systemTemp.createTempSync().path);
    mock('xyz.luan/audioplayers', (_) async => null);
    mock('xyz.luan/audioplayers.global', (_) async => null);
    mock('flutter_tts', (call) {
      if (call.method != 'speak') return Future.value(1);
      said.add('${call.arguments is Map ? call.arguments['text'] : call.arguments}');
      if (said.length > 1) return Future.value(1);
      started.complete();
      // Android never answers a speak call that was stopped halfway.
      return Completer<Object?>().future;
    });

    final voice = CompanionVoice();
    final first = voice.speak('a long story');
    await started.future;
    voice.stop();
    await first.timeout(const Duration(seconds: 2));
    await voice.speak('I am listening').timeout(const Duration(seconds: 2));
    expect(said, ['a long story', 'I am listening']);
  });
}
