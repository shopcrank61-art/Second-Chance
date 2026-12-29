import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/barge_in.dart';
import 'package:second_chance/natural_voice.dart';
import 'package:second_chance/spoken_text.dart';
import 'package:second_chance/voice_ladder.dart';

void main() {
  test('numbers are said the way a person says them', () {
    for (final (written, said) in [
      ('Call or text 988 now.', 'Call or text nine, eight, eight now.'),
      ('Call 911.', 'Call nine, one, one.'),
      ('Call 1-800-662-4357, it is free.',
          'Call one, eight zero zero, six six two, four three five seven, it is free.'),
      ('47 days and \$1,240 kept.', 'forty-seven days and one thousand two hundred forty dollars kept.'),
      ('See you at 7:30 or 8:00.', 'See you at seven thirty or eight.'),
      ('**You** did it \u{1F389}', 'You did it'),
      ('That\'s yours, Lee.', 'That\'s yours, Lee.'),
    ]) {
      expect(spokenText(written), said);
    }
  });

  test('a reply is spoken in whole sentences, not chopped at commas', () {
    final chunker = SentenceChunker();
    const reply = 'Yeah. That is a lot to carry, and you are still here, talking to me. What set it off? ';
    final chunks = [for (final word in reply.split(' ')) ...chunker.add('$word ')];
    expect(chunks, ['Yeah. That is a lot to carry, and you are still here, talking to me.', 'What set it off?']);
    expect(chunker.flush(), isNull);
  });

  test('silence around speech shrinks to a breath and every word stays', () {
    const rate = 1000;
    final sound = Float32List(3000)..fillRange(1000, 2000, 0.5);
    final trimmed = trimSilence(sound, rate);
    expect(trimmed.where((s) => s == 0.5).length, 1000);
    expect(trimmed.length, lessThan(1400));
  });

  group('cutting in', () {
    bool talkOver(CutInGate gate, {required double echo, required double person}) {
      for (var i = 0; i < 100; i++) {
        if (gate.hears(loudness: echo, voice: true, coachTalking: true)) return true;
      }
      for (var i = 0; i < 40; i++) {
        if (gate.hears(loudness: person, voice: true, coachTalking: true)) return true;
      }
      return false;
    }

    test('the coach never cuts itself off by hearing its own voice', () {
      expect(talkOver(CutInGate(), echo: 0.2, person: 0.2), isFalse);
    });
    test('a person talking over the coach is heard', () {
      expect(talkOver(CutInGate(), echo: 0.02, person: 0.15), isTrue);
    });
    test('noise while the coach is thinking does not lose the reply', () {
      final gate = CutInGate();
      expect([for (var i = 0; i < 100; i++) gate.hears(loudness: 0.3, voice: true, coachTalking: false)],
          everyElement(isFalse));
    });
  });

  test('an interrupted voice download goes on where it stopped', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final files = Directory.systemTemp.createTempSync('voice_test');
    addTearDown(() => files.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => files.path);
    final name = Uri.parse(NaturalVoice.packUrl).pathSegments.last.replaceAll('.tar.bz2', '');
    final pack = BZip2Encoder().encodeBytes(
        TarEncoder().encodeBytes(Archive()..addFile(ArchiveFile.string('$name/tts.json', '{}'))));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final asked = <String?>[];
    server.listen((req) async {
      final range = req.headers.value('range');
      asked.add(range);
      final from = range == null ? 0 : int.parse(RegExp(r'\d+').firstMatch(range)![0]!);
      final socket = await (req.response
            ..statusCode = range == null ? 200 : 206
            ..contentLength = pack.length - from)
          .detachSocket();
      socket.add(pack.sublist(from, range == null ? 20 : null));
      await socket.flush();
      await socket.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final url = 'http://127.0.0.1:${server.port}/pack';
      expect(await NaturalVoice.download(url: url), isFalse);
      expect(NaturalVoice.problem.value, isNotNull);
      expect(await NaturalVoice.download(url: url), isTrue);
    }, _RealNetwork());
    expect(asked, [null, 'bytes=20-']);
    expect(NaturalVoice.ready.value, isTrue);
    expect(NaturalVoice.problem.value, isNull);
  });
}

/// Tests block the network; this one talks to its own server.
class _RealNetwork extends HttpOverrides {}
