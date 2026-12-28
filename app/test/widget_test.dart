import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/coach.dart';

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
}
