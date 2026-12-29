import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/coach.dart';
import 'package:second_chance/conversation.dart';
import 'package:second_chance/safety.dart';
import 'package:second_chance/voice_ladder.dart';

const lee = CoachContext('Lee', 'Sam', 'Gentle', 30);

Future<String> local(String text, [CoachContext ctx = lee]) => LocalCoachBrain().reply(text, ctx);

/// Runs [body] against a real local server that answers every turn with [sse].
Future<void> withWorker(String sse, Future<void> Function(String url, List<Map> requests) body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final requests = <Map>[];
  server.listen((req) async {
    requests.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map);
    req.response.headers.set('content-type', 'text/event-stream; charset=utf-8');
    req.response.write(sse);
    await req.response.close();
  });
  await body('http://127.0.0.1:${server.port}', requests);
  await server.close(force: true);
}

void main() {
  final phrases = jsonDecode(File('../shared/safety_phrases.json').readAsStringSync()) as Map;

  test('safety phrases are routed on the phone, ordinary talk is not', () {
    for (final p in phrases['crisis'] as List) {
      expect(safetyKind(p), SafetyKind.crisis, reason: p);
    }
    for (final p in phrases['medical'] as List) {
      expect(safetyKind(p), SafetyKind.medical, reason: p);
    }
    for (final p in phrases['none'] as List) {
      expect(safetyKind(p), isNull, reason: p);
    }
  });

  test('a streamed reply is heard once, not once per event type', () async {
    const sse = 'event: meta\ndata: {"model":"m","crisis":false}\n\n'
        'event: delta\ndata: {"text":"Hey Lee."}\n\n'
        'event: sentence\ndata: {"text":"Hey Lee."}\n\n'
        'event: delta\ndata: {"text":" You okay?"}\n\n'
        'event: sentence\ndata: {"text":"You okay?"}\n\n'
        'event: done\ndata: {"done":true,"truncated":false}\n\n';
    await withWorker(sse, (url, _) async {
      final reply = await cloudCoachTokens(
              input: 'hey', persona: const PersonaPacket(lee, []), install: 'x', baseUrl: url)
          .join();
      expect(reply, 'Hey Lee. You okay?');
    });
  });

  test('the coach is sent the newest turns and what it was asked to remember', () async {
    final turns = [for (var i = 0; i < 20; i++) {'who': i.isEven ? 'me' : 'coach', 'text': 'turn $i'}];
    const ctx = CoachContext('Lee', 'Sam', 'Gentle', 30, why: 'my daughter');
    await withWorker('event: done\ndata: {"done":true}\n\n', (url, requests) async {
      await cloudCoachTokens(
              input: 'now', persona: PersonaPacket(ctx, turns), install: 'x', baseUrl: url)
          .drain<void>();
      final sent = (requests.single['recent_turns'] as List).map((t) => t['text']).toList();
      expect(sent.last, 'turn 19');
      expect(sent, isNot(contains('turn 0')));
      expect(requests.single['persona']['my_why'], 'my daughter');
    });
  });

  group('coachReply', () {
    Stream<String> down(String _) => const Stream.empty();
    Stream<String> up(String _) => Stream.fromIterable(['Hi ', 'there.']);

    test('uses the online coach when it answers', () async {
      final parts = await coachReply(text: 'hey', ctx: lee, cloud: up).toList();
      expect(parts.map((p) => p.text).join(), 'Hi there.');
      expect(parts.first.source, ReplySource.cloud);
    });
    test('falls back to the phone and says so when the online coach is silent', () async {
      final parts = await coachReply(text: 'I am bored', ctx: lee, cloud: down).toList();
      expect(parts.single.source, ReplySource.phone);
      expect(parts.single.text, isNotEmpty);
    });
    test('never sends a crisis or anything in offline mode to the network', () async {
      var calls = 0;
      Stream<String> count(String t) {
        calls++;
        return up(t);
      }

      final crisis = await coachReply(text: 'I want to die', ctx: lee, cloud: count).toList();
      expect(crisis.single.source, ReplySource.safety);
      expect(crisis.single.text, contains('988'));
      await coachReply(text: 'hey', ctx: lee, cloud: null).toList();
      expect(calls, 0);
    });
  });

  group('phone coach', () {
    test('does not mistake words inside other words for a topic', () async {
      final greeting = await local('hi');
      for (final t in ['I was thinking about this thing', 'work was a great deal of sweat']) {
        expect(await local(t), isNot(greeting), reason: t);
        expect(await local(t), isNot(contains('Hungry')), reason: t);
      }
      expect(await local('I made dinner for my mom'), isNot(contains('Anger')));
    });
    test('a slip gets care, the past tense of used to does not', () async {
      expect(await local('I drank last night'), contains('Thank you for telling me'));
      expect(await local('I used to love fishing'), isNot(contains('slip')));
      expect(await local('I have not used today'), isNot(contains('slip')));
    });
    test('a craving brings back the reason they gave', () async {
      const ctx = CoachContext('Lee', 'Sam', 'Gentle', 30, why: 'my daughter');
      expect(await local('I really want a drink', ctx), contains('my daughter'));
    });
    test('remembers a craving when they answer the question about it', () async {
      const ctx = CoachContext('Lee', 'Sam', 'Gentle', 30, lastSaid: 'I have a craving');
      expect(await local('my boss yelled at me', ctx), isNot(await local('my boss yelled at me')));
    });
    test('says it is an AI when asked', () async {
      expect(await local('are you a real person?'), contains('AI'));
    });
    test('does not repeat the same open reply twice running', () async {
      const a = CoachContext('Lee', 'Sam', 'Gentle', 30, turn: 1);
      const b = CoachContext('Lee', 'Sam', 'Gentle', 30, turn: 2);
      expect(await local('it was a tuesday', a), isNot(await local('it was a tuesday', b)));
    });
  });
}
