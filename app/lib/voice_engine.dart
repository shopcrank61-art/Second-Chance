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

  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    // Kokoro natural voice first when downloaded; device voice fallback.
    final ok = await kokoro.speak(text, voiceId: _voiceId, speed: _speed);
    if (!ok) await _tts.speak(text);
  }

  Future<void> stop() async {
    await kokoro.stop();
    await _tts.stop();
  }
}
