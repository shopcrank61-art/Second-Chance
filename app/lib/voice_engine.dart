import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'mouth_track.dart';
import 'natural_voice.dart';
import 'spoken_text.dart';

/// The coach's voice: the natural one when it is on the phone, otherwise the
/// phone's own. Always says something, and always in order.
class CompanionVoice {
  final _tts = FlutterTts();
  final NaturalVoice natural;
  CompanionVoice({NaturalVoice? natural}) : natural = natural ?? NaturalVoice();

  String _voiceId = 'af_heart';
  double _speed = 1.0;
  bool _ready = false;

  /// True while sound is coming out, false while a reply is being prepared.
  bool get talking => _talking;
  bool _talking = false;

  final _speaking = Stopwatch();

  /// How the coach's mouth is held right now.
  MouthShape get mouth {
    if (!_talking) return MouthShape.closed;
    return natural.mouth ?? MouthShape.guess(_speaking.elapsedMilliseconds / 1000);
  }

  static const voiceChoices = <Map<String, String>>[
    {'id': 'af_heart', 'label': 'Heart (female)', 'gender': 'female', 'locale': 'en-US'},
    {'id': 'af_bella', 'label': 'Bella (female, lower)', 'gender': 'female', 'locale': 'en-US'},
    {'id': 'bf_emma', 'label': 'Emma (female)', 'gender': 'female', 'locale': 'en-US'},
    {'id': 'am_michael', 'label': 'Michael (male)', 'gender': 'male', 'locale': 'en-US'},
    {'id': 'am_adam', 'label': 'Adam (deep male)', 'gender': 'male', 'locale': 'en-US'},
  ];

  Future<void> init(Map<String, dynamic> coach) async {
    if (_ready) return;
    _ready = true;
    await _tts.awaitSpeakCompletion(true);
    await applyChoice(coach);
  }

  Future<void> applyChoice(Map<String, dynamic> coach) async {
    final choiceId = (coach['voiceId'] as String?) ?? 'af_heart';
    _voiceId = choiceId;
    _speed = (((coach['voiceRate'] as num? ?? 0.5).toDouble()) * 2).clamp(0.7, 1.4);
    final choice = voiceChoices.firstWhere((v) => v['id'] == choiceId,
        orElse: () => voiceChoices.first);
    await _tts.setLanguage(choice['locale']!);
    // Pick the most natural device voice matching gender/locale. Android
    // neural voices carry names like en-us-x-tpf-local / ...-network.
    try {
      final voices = await _tts.getVoices;
      if (voices is List) {
        final wantFemale = choice['gender'] == 'female';
        Map? best;
        var bestScore = -1;
        for (final v in voices) {
          if (v is! Map) continue;
          final name = '${v['name']}'.toLowerCase();
          final locale = '${v['locale']}'.toLowerCase();
          if (!locale.startsWith(choice['locale']!.toLowerCase().substring(0, 2))) {
            continue;
          }
          var score = 0;
          if (locale == choice['locale']!.toLowerCase()) score += 4;
          if (name.contains('network')) score += 3;
          if (name.contains('neural') || name.contains('natural')) score += 3;
          final femaleHints = ['female', 'tpf', 'sfg', 'iob', 'aef', 'ana', 'zira', 'samantha'];
          final maleHints = ['male', 'tpm', 'iog', 'iom', 'rjs', 'david', 'daniel'];
          final isFemale = femaleHints.any(name.contains);
          final isMale = maleHints.any(name.contains);
          if (wantFemale && isFemale) score += 5;
          if (!wantFemale && isMale) score += 5;
          if (score > bestScore) {
            bestScore = score;
            best = v;
          }
        }
        if (best != null) {
          await _tts.setVoice(
              {'name': '${best['name']}', 'locale': '${best['locale']}'});
        }
      }
    } catch (_) {
      // System default voice still speaks; text always works.
    }
    final rate = (coach['voiceRate'] as num? ?? 0.5).toDouble();
    await _tts.setSpeechRate(rate.clamp(0.2, 0.9));
    final pitch = (coach['voicePitch'] as num? ?? 1.0).toDouble();
    await _tts.setPitch(pitch.clamp(0.6, 1.6));
  }

  // One sentence plays while the next is prepared, so there is no gap.
  Future<String?> _prepared = Future.value();
  Future<void> _queue = Future.value();
  int _generation = 0;

  Completer<void> _stopped = Completer<void>();

  /// Speaks after anything already queued. Done when spoken or stopped.
  Future<void> speak(String text) {
    final words = spokenText(text);
    if (words.isEmpty) return Future.value();
    final gen = _generation;
    final clip = _prepared = _prepared.then(
        (_) => gen == _generation ? natural.prepare(words, voiceId: _voiceId, speed: _speed) : null);
    _queue = _queue.then((_) async {
      final wav = await clip;
      if (gen != _generation) {
        if (wav != null) await natural.discard(wav);
        return;
      }
      _talking = true;
      _speaking.start();
      if (wav == null) {
        await _tts.speak(words);
      } else {
        await natural.play(wav);
      }
      if (gen == _generation) _talking = false;
    });
    return Future.any([_queue, _stopped.future]);
  }

  /// Goes quiet now. The next reply waits for the players to stop, but not
  /// for the old speech: Android never reports speech that was cut off.
  Future<void> stop() {
    _generation++;
    _talking = false;
    _stopped.complete();
    _stopped = Completer<void>();
    return _queue = _stopPlayers();
  }

  Future<void> _stopPlayers() async {
    try {
      await natural.stop();
      await _tts.stop();
    } on PlatformException catch (e) {
      debugPrint('voice stop failed: ${e.code}');
    }
  }
}
