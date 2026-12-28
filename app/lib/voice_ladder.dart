import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'coach.dart';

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
        // Journal, mood history and streak details are never included.
      };

  List<Map<String, String>> get recentJson => recentTurns
      .take(8)
      .map((m) => {
            'role': m['who'] == 'me' ? 'user' : 'assistant',
            'text': m['text'] ?? '',
          })
      .toList();
}

String _installId = '';
String installId(Map<String, dynamic> d) {
  if (_installId.isNotEmpty) return _installId;
  final existing = d['installId'] as String?;
  if (existing != null && existing.isNotEmpty) return _installId = existing;
  final r = Random.secure();
  _installId =
      List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
  d['installId'] = _installId;
  return _installId;
}

/// Streams a coach reply from the Worker, sentence by sentence, so speech
/// can start at the first sentence. Yields null on any failure/quota so the
/// caller steps down to the local coach invisibly.
Stream<String> cloudCoachSentences({
  required String input,
  required PersonaPacket persona,
  required String install,
}) async* {
  if (coachWorkerUrl.isEmpty) return;
  // Crisis check happens locally before anything leaves the phone.
  if (isCrisis(input)) {
    yield crisisReply;
    return;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client
        .postUrl(Uri.parse('$coachWorkerUrl/coach/turn'))
        .timeout(const Duration(seconds: 10));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({
      'transcript': input,
      'persona': persona.toJson(),
      'recent_turns': persona.recentJson,
      'install_id': install,
    }));
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) return; // quota / step-down signal
    var buffer = '';
    await for (final chunk in res.transform(utf8.decoder)) {
      // Worker streams SSE: data: {"t":"token"} lines, data: [DONE] ends.
      buffer += chunk;
      final lines = buffer.split('\n');
      buffer = lines.removeLast();
      for (final line in lines) {
        final s = line.trim();
        if (!s.startsWith('data:')) continue;
        final payload = s.substring(5).trim();
        if (payload == '[DONE]') return;
        try {
          final j = jsonDecode(payload) as Map<String, dynamic>;
          final t = (j['delta'] ?? j['t'] ?? j['text']) as String?;
          if (t != null && t.isNotEmpty) yield t;
          if (j['step_down'] == true) return;
        } catch (_) {
          // Ignore malformed keepalive lines.
        }
      }
    }
  } catch (_) {
    return; // offline / timeout: caller steps down
  } finally {
    client.close(force: true);
  }
}

/// Splits streamed text into speakable chunks. Clause-level: first chunk
/// as early as ~25 chars at a comma/semicolon so speech starts fast, then
/// sentence ends or 40+ char clauses. Feels like a person, not a reader.
class SentenceChunker {
  String _buf = '';
  bool _first = true;
  static final _sentence = RegExp(r'([.!?…]+["”)]?\s+)');
  static final _clause = RegExp(r'([,;:]+\s+)');

  List<String> add(String token) {
    _buf += token;
    final out = <String>[];
    while (true) {
      final minLen = _first ? 25 : 40;
      final s = _sentence.firstMatch(_buf);
      final cEarly = _clause.allMatches(_buf).where((m) => m.end >= minLen).firstOrNull;
      if (cEarly != null &&
          cEarly.end >= minLen &&
          (s == null || cEarly.end < s.end)) {
        out.add(_buf.substring(0, cEarly.end).trim());
        _buf = _buf.substring(cEarly.end);
        _first = false;
        continue;
      }
      if (s != null && s.end >= 12) {
        out.add(_buf.substring(0, s.end).trim());
        _buf = _buf.substring(s.end);
        _first = false;
        continue;
      }
      final c = _clause.allMatches(_buf).where((m) => m.end >= minLen).firstOrNull;
      if (c != null && c.end >= minLen) {
        out.add(_buf.substring(0, c.end).trim());
        _buf = _buf.substring(c.end);
        _first = false;
        continue;
      }
      break;
    }
    return out.where((s) => s.isNotEmpty).toList();
  }

  String? flush() {
    final s = _buf.trim();
    _buf = '';
    _first = true;
    return s.isEmpty ? null : s;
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
