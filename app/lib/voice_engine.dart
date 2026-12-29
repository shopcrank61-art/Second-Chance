import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'kokoro_voice.dart';

/// Companion voice. Default is a natural female voice chosen from the
/// device's neural voices; Kokoro on-device (see VOICE-PLAN.md) plugs in
/// behind this same interface. Never a dead button: every path speaks or
/// falls back to text.
class CompanionVoice {
  final _tts = FlutterTts();
  final kokoro = KokoroVoice();
  String _voiceId = 'af_heart';
  double _speed = 1.0;
  bool _ready = false;
  String activeVoiceName = '';

  /// Which voice actually spoke last: true = Kokoro natural, false = device.
  bool? lastSpokeNatural;
  bool kokoroDownloaded = false;

  String get statusLine {
    if (kokoro.lastError != null) return 'Natural voice problem: ${kokoro.lastError}';
    if (!kokoroDownloaded) {
      return 'Robot device voice: natural voice is not downloaded yet.';
    }
    if (lastSpokeNatural == false) {
      return 'Natural voice downloaded but last reply fell back to robot voice.';
    }
    return 'Natural Kokoro voice active.';
  }

  Future<void> refreshKokoroState() async {
    kokoroDownloaded = await kokoro.isDownloaded();
  }

  static const voiceChoices = <Map<String, String>>[
    {'id': 'af_heart', 'label': 'Heart (warm female)', 'gender': 'female', 'locale': 'en-US'},
    {'id': 'af_bella', 'label': 'Bella (bright female)', 'gender': 'female', 'locale': 'en-US'},
    {'id': 'bf_emma', 'label': 'Emma (British female)', 'gender': 'female', 'locale': 'en-GB'},
    {'id': 'am_michael', 'label': 'Michael (warm male)', 'gender': 'male', 'locale': 'en-US'},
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
          activeVoiceName = '${best['name']}';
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

  // Strictly serial speech queue: one chunk at a time, in order,
  // cancellable. Parallel futures on one player cut each other off.
  Future<void> _queue = Future.value();
  int _generation = 0;

  Completer<void> _stopped = Completer<void>();

  /// Speaks after anything already queued. Done when spoken or stopped.
  Future<void> speak(String text) {
    if (text.trim().isEmpty) return Future.value();
    final gen = _generation;
    _queue = _queue.then((_) async {
      if (gen != _generation) return; // cancelled by stop()/barge-in
      final ok = await kokoro.speak(text, voiceId: _voiceId, speed: _speed);
      lastSpokeNatural = ok;
      await refreshKokoroState();
      if (!ok && gen == _generation) await _tts.speak(text);
    });
    return Future.any([_queue, _stopped.future]);
  }

  /// Goes quiet now. The next reply waits for the players to stop, but not
  /// for the old speech: Android never reports speech that was cut off.
  Future<void> stop() {
    _generation++;
    _stopped.complete();
    _stopped = Completer<void>();
    return _queue = _stopPlayers();
  }

  Future<void> _stopPlayers() async {
    try {
      await kokoro.stop();
      await _tts.stop();
    } on PlatformException catch (e) {
      debugPrint('voice stop failed: ${e.code}');
    }
  }
}
