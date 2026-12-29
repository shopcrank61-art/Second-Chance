import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/main.dart';
import 'package:second_chance/portrait.dart';
import 'package:second_chance/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

String pictureIn(WidgetTester tester, Finder portrait) {
  final image = tester.widget<Image>(find.descendant(of: portrait, matching: find.byType(Image)));
  return ((image.image as ResizeImage).imageProvider as AssetImage)
      .assetName
      .replaceAll(RegExp(r'^assets/people/|\.webp$'), '');
}

Future<String> draw(WidgetTester tester, Map<String, dynamic> coach) async {
  await tester.pumpWidget(MaterialApp(home: CoachPortrait(coach: coach)));
  return pictureIn(tester, find.byType(CoachPortrait));
}

void main() {
  test('every person has a picture in every outfit', () {
    for (final person in Person.all) {
      for (final outfit in person.outfits.keys) {
        final picture = File(CoachLook(person.id, outfit).asset);
        expect(picture.existsSync(), isTrue, reason: picture.path);
      }
    }
  });

  testWidgets('a coach designed in an older version becomes the closest person', (tester) async {
    for (final (coach, picture) in <(Map<String, dynamic>, String)>[
      ({'look': {'face': 5, 'skin': 4, 'hair': 'braids'}}, 'woman2_leather'),
      ({'look': {'face': 0, 'skin': 2, 'hair': 'fade'}}, 'man2_leather'),
      ({'look': {'face': 6, 'skin': 0, 'hairColor': 'red'}}, 'woman5_leather'),
      ({'skin': 4, 'hairStyle': 'Long', 'voiceId': 'bf_emma'}, 'woman2_leather'),
      ({'skin': 0, 'hairStyle': 'Bald', 'beard': true, 'voiceId': 'am_adam'}, 'man3_leather'),
      ({}, 'woman1_leather'),
      ({'look': {'person': 'from the future', 'outfit': 'spacesuit'}}, 'woman1_leather'),
    ]) {
      expect(await draw(tester, coach), picture);
    }
  });

  testWidgets('choosing a person and an outfit is remembered, and the voice fits', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final data = defaults();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: CoachSettings(d: data, save: () => Store.save(data))));
    Map saved() => Store.data['coach'] as Map;
    final preview = find.byKey(const Key('coach-preview'));

    await tester.tap(find.bySemanticsLabel('Women: Curly hair, 30s'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Outfit: Evening dress'));
    await tester.pump();
    expect(pictureIn(tester, preview), 'woman2_evening');
    expect(saved()['look'], {'person': 'woman2', 'outfit': 'evening'});
    expect(saved()['voiceId'], 'af_heart');

    await tester.tap(find.bySemanticsLabel('Men: Short beard, 40s'));
    await tester.pump();
    expect(pictureIn(tester, preview), 'man1_evening');
    expect(saved()['voiceId'], startsWith('am_'));
  });
}
