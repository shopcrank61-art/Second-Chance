import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/coach.dart';
import 'package:second_chance/voice_ladder.dart';

void main() {
  test('persona packet carries chosen name, no journal', () {
    final packet = PersonaPacket(
        const CoachContext('Lee', 'Michelle', 'Direct', 30, callsYou: 'Big Daddy'),
        const []);
    final j = packet.toJson();
    expect(j['call_user'], 'Big Daddy');
    expect(j.containsKey('journal'), isFalse);
  });
}
