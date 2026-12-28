import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/coach.dart';
import 'package:second_chance/voice_ladder.dart';
import 'package:second_chance/kokoro_voice.dart';

void main() {
  test('crisis detection routes to 988', () {
    expect(isCrisis('I want to kill myself'), isTrue);
    expect(isCrisis('I had a good day'), isFalse);
  });
  test('local coach replies without network', () async {
    final reply = await LocalCoachBrain()
        .reply('I am bored', const CoachContext('Lee', 'Sam', 'Gentle', 30));
    expect(reply.isNotEmpty, isTrue);
  });
  test('sentence chunker splits streamed reply', () {
    final c = SentenceChunker();
    final out = [...c.add('Hey Big Daddy, '), ...c.add('you did it. How are you feeling today?')];
    expect(out.length, greaterThanOrEqualTo(1));
    expect(out.first, contains('Big Daddy'));
  });
  test('clause chunker speaks first clause early', () {
    final c = SentenceChunker();
    final out = c.add('Yeah Big Daddy, I hear you on that one, and we will get through tonight together.');
    expect(out.length, greaterThanOrEqualTo(1));
    expect(out.first.length, lessThan(60));
  });
  test('kokoro default voice is af_heart sid 3', () {
    expect(KokoroVoice.sidByVoiceId['af_heart'], 3);
  });
  test('persona packet carries chosen name, no journal', () {
    final packet = PersonaPacket(
        const CoachContext('Lee', 'Michelle', 'Direct', 30, callsYou: 'Big Daddy'),
        const []);
    final j = packet.toJson();
    expect(j['call_user'], 'Big Daddy');
    expect(j.containsKey('journal'), isFalse);
  });
}
