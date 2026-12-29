import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'coach.dart';
import 'safety.dart';

/// Free voice ladder (see VOICE-PLAN.md):
///  rung 1: Cloudflare Worker + Workers AI brain, streamed, spoken on-device
///  rung 2: Gemini Live realtime, behind a flag, off until Lee enables it
///  rung 3: local rule-based coach, always available, offline
/// No API key ever ships in the APK. The Worker holds all secrets.

/// Worker base URL. Empty until the Worker is deployed; empty means the app
/// quietly uses the local coach (rung 3) with the on-device voice.
/// Set at build time: --dart-define=COACH_WORKER_URL=https://...
const coachWorkerUrl = String.fromEnvironment('COACH_WORKER_URL',
    defaultValue: 'https://second-chance-coach.lee-0c3.workers.dev');

/// Gemini Live realtime flag. Default off. Even when on, the Worker must
/// also have realtime enabled with a budget cap and a key secret, or it
/// answers use_standard_voice and the app stays on rung 1.
const realtimeVoiceEnabled =
    bool.fromEnvironment('REALTIME_VOICE', defaultValue: false);

class PersonaPacket {
  final CoachContext ctx;
  final List<Map<String, String>> recentTurns;
  const PersonaPacket(this.ctx, this.recentTurns);

  Map<String, dynamic> toJson() => {
        'companion_name': ctx.coachName,
        'call_user': ctx.address,
        'traits': [ctx.personality, ...ctx.traits],
        'speaking_style': ctx.talkStyle,
        'story': ctx.story,
        'sober_days': ctx.soberDays,
        if (ctx.why.isNotEmpty) 'my_why': ctx.why,
        if (ctx.triggers.isNotEmpty) 'my_triggers': ctx.triggers,
        if (ctx.helps.isNotEmpty) 'what_helps': ctx.helps,
        // Journal, mood history and streak details are never included.
      };

  /// The newest turns, oldest first, without the message being sent now.
  List<Map<String, String>> get recentJson => recentTurns
      .skip(max(0, recentTurns.length - 10))
      .map((m) => {
            'role': m['who'] == 'me' ? 'user' : 'assistant',
            'text': m['text'] ?? '',
          })
      .toList();
}

String installId(Map<String, dynamic> d) {
  final existing = d['installId'] as String?;
  if (existing != null && existing.isNotEmpty) return existing;
  final r = Random.secure();
  return d['installId'] =
      List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
}

/// Streams a coach reply from the Worker as it is written, so speech can
/// start early. Ends without a word on any failure or quota limit, so the
/// caller can step down to the local coach.
Stream<String> cloudCoachTokens({
  required String input,
  required PersonaPacket persona,
  required String install,
  String baseUrl = coachWorkerUrl,
}) async* {
  // Nothing dangerous leaves the phone: safety replies are local.
  if (baseUrl.isEmpty || safetyKind(input) != null) return;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client
        .postUrl(Uri.parse('$baseUrl/coach/turn'))
        .timeout(const Duration(seconds: 10));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'transcript': input,
      'persona': persona.toJson(),
      'recent_turns': persona.recentJson,
      'install_id': install,
    }));
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      debugPrint('online coach stepped down: HTTP ${res.statusCode}');
      return;
    }
    final lines = res
        .timeout(const Duration(seconds: 15))
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    var event = '';
    await for (final line in lines) {
      if (line.startsWith('event:')) event = line.substring(6).trim();
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload == '[DONE]') return;
      final j = jsonDecode(payload) as Map<String, dynamic>;
      if (j['step_down'] == true) {
        debugPrint('online coach stepped down: ${j['error']}');
        return;
      }
      // "sentence" events repeat the words the "delta" events already carried.
      if (event == 'sentence') continue;
      final text = j['text'] ?? j['t'] ?? j['delta'];
      if (text is String && text.isNotEmpty) yield text;
    }
  } on IOException catch (e) {
    debugPrint('online coach unreachable: ${e.runtimeType}');
  } on TimeoutException {
    debugPrint('online coach timed out');
  } on FormatException {
    debugPrint('online coach sent an unreadable reply');
  } finally {
    client.close(force: true);
  }
}

/// Splits streamed text into whole sentences to speak. A person's voice rises
/// and falls over a sentence, so only a very long one is split at a comma.
class SentenceChunker {
  static const _shortest = 12, _longest = 180;
  static final _sentence = RegExp(r'[.!?…]+["”)]?\s+');
  static final _clause = RegExp(r'[,;:]+\s+');
  String _buf = '';

  List<String> add(String token) {
    _buf += token;
    final out = <String>[];
    while (true) {
      var end = _sentence.allMatches(_buf).where((m) => m.end > _shortest).firstOrNull?.end;
      if (end == null && _buf.length > _longest) end = _clause.allMatches(_buf).lastOrNull?.end;
      if (end == null) return out;
      out.add(_buf.substring(0, end).trim());
      _buf = _buf.substring(end);
    }
  }

  String? flush() {
    final rest = _buf.trim();
    _buf = '';
    return rest.isEmpty ? null : rest;
  }
}

/// Asks the Worker for a Gemini Live session. Returns null when realtime is
/// off, capped, or unconfigured; the app then stays on rung 1.
Future<Map<String, dynamic>?> requestRealtimeSession({
  required PersonaPacket persona,
  required String install,
}) async {
  if (!realtimeVoiceEnabled || coachWorkerUrl.isEmpty) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client
        .postUrl(Uri.parse('$coachWorkerUrl/voice/session'))
        .timeout(const Duration(seconds: 10));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'persona': persona.toJson(), 'install_id': install}));
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) return null;
    final body = await res.transform(utf8.decoder).join();
    final j = jsonDecode(body) as Map<String, dynamic>;
    if (j['use_standard_voice'] == true) return null;
    return j; // {token, model, wsUrl} ephemeral, single-use
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
