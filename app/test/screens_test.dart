import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/content.dart';
import 'package:second_chance/habits.dart';
import 'package:second_chance/main.dart';
import 'package:second_chance/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> open(WidgetTester tester, String tab, [Map<String, dynamic> data = const {}]) async {
  SharedPreferences.setMockInitialValues({});
  await Store.init();
  await Store.save({...defaults(), 'voicePromptDismissed': true, ...data});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SecondChanceApp());
  await tester.tap(find.text(tab).last);
  await tester.pump();
}

void main() {
  testWidgets('the conversation is still there after leaving the coach', (tester) async {
    await open(tester, 'Coach', {
      'chat': [
        {'who': 'me', 'text': 'rough day'},
        {'who': 'coach', 'text': 'Tell me about it.'},
      ],
    });
    expect(find.text('Tell me about it.'), findsOneWidget);
    await tester.tap(find.text('Home').last);
    await tester.pump();
    await tester.tap(find.text('Coach').last);
    await tester.pump();
    expect(find.text('Tell me about it.'), findsOneWidget);
  });

  testWidgets('a long conversation opens at the newest message', (tester) async {
    await open(tester, 'Coach', {
      'chat': [for (var i = 0; i < 40; i++) {'who': 'me', 'text': 'message $i'}],
    });
    await tester.pump();
    expect(find.text('message 39'), findsOneWidget);
  });

  testWidgets('a crisis message shows buttons that reach real people', (tester) async {
    final coach = {...defaults()['coach'] as Map<String, dynamic>, 'speak': false};
    await open(tester, 'Coach', {'coach': coach});
    await tester.enterText(find.byType(TextField), 'I want to die');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.text('Call 988'), findsOneWidget);
    expect((Store.data['chat'] as List).length, 2);
  });

  testWidgets('an unfinished journal entry survives switching tabs', (tester) async {
    await open(tester, 'Journal');
    await tester.enterText(find.byType(TextField), 'today was hard');
    await tester.tap(find.text('Home').last);
    await tester.pump();
    await tester.tap(find.text('Journal').last);
    await tester.pump();
    expect(find.text('today was hard'), findsOneWidget);
  });

  testWidgets('asking for another idea gives another idea', (tester) async {
    await open(tester, 'More');
    String idea() => tester.widget<Text>(find.byKey(const Key('boredom-idea'))).data!;
    final first = idea();
    await tester.ensureVisible(find.text('Another idea'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another idea'));
    await tester.pump();
    expect(idea(), isNot(first));
  });

  testWidgets('community says up front that posts stay on this phone', (tester) async {
    await open(tester, 'Community');
    expect(find.textContaining('Nobody else can see'), findsOneWidget);
  });

  test('a streak is not lost before today is over', () {
    final habits = {
      '2026-03-01': {'walk': true, 'water': 4},
      '2026-03-02': {'walk': true, 'water': 1},
    };
    final today = DateTime(2026, 3, 3, 8);
    expect(habitStreak(habits, 'walk', today), 2);
    expect(habitStreak(habits, 'water', today), 0);
    expect(habitStreak({...habits, '2026-03-03': {'walk': true}}, 'walk', today), 3);
  });

  test('milestones read like the chips people know, and never run out', () {
    expect([for (final m in [1, 30, 270, 365, 548, 1095]) milestoneLabel(m)],
        ['1 day', '1 month', '9 months', '1 year', '18 months', '3 years']);
    expect('${milestoneLabel(60, before: true)} chip', '2 month chip');
    expect(nextMilestone(3650), 11 * 365);
    expect(milestoneProgress(45), 0.5);
    expect(milestoneProgress(30), 0);
  });

  testWidgets('beating a craving counts on the first tap', (tester) async {
    await open(tester, 'Home', {
      'soberStart': DateTime.now().subtract(const Duration(days: 47)).toIso8601String(),
    });
    await tester.tap(find.text('I beat a craving'));
    await tester.pump();
    expect(find.text('craving beaten'), findsOneWidget);
    expect(Store.data['cravingsBeaten'], 1);
  });
}
