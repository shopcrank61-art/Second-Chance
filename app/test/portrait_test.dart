import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/main.dart';
import 'package:second_chance/portrait.dart';
import 'package:second_chance/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<String> layersIn(WidgetTester tester, Finder portrait) => [
      for (final image in tester.widgetList<Image>(find.descendant(of: portrait, matching: find.byType(Image))))
        ((image.image as ResizeImage).imageProvider as AssetImage)
            .assetName
            .replaceAll(RegExp(r'^assets/avatars/|\.webp$'), ''),
    ];

Future<List<String>> draw(WidgetTester tester, Map<String, dynamic> coach) async {
  await tester.pumpWidget(MaterialApp(home: CoachPortrait(coach: coach)));
  return layersIn(tester, find.byType(CoachPortrait));
}

void main() {
  test('every choice has its picture, on every face', () {
    for (final face in AvatarLook.choices['face']!.keys) {
      for (final MapEntry(key: part, value: options) in AvatarLook.choices.entries) {
        for (final option in options.keys) {
          final look = AvatarLook({...AvatarLook.start, 'face': face, part: option});
          for (final layer in look.layers) {
            expect(File(layer.asset).existsSync(), isTrue, reason: layer.asset);
          }
        }
      }
    }
  });

  testWidgets('a coach designed in the old version keeps their look', (tester) async {
    expect(
        await draw(tester, {
          'skin': 4, 'hairStyle': 'Long', 'hairColor': 5, 'shirt': 1,
          'glasses': true, 'beard': false, 'voiceId': 'bf_emma',
        }),
        ['4/skin4', '4/eyes_brownlight', '4/brows', '4/top_tee', '4/hair_long', '4/glasses_square']);
    expect(
        await draw(tester, {'skin': 0, 'hairStyle': 'Bald', 'beard': true, 'voiceId': 'am_adam'}),
        ['0/skin0', '0/eyes_brownlight', '0/brows', '0/beard_short_beard', '0/top_tee']);
  });

  testWidgets('a choice this version does not know falls back instead of a hole', (tester) async {
    final layers = await draw(tester, {'look': {...AvatarLook.start, 'hair': 'from the future', 'face': 99}});
    expect(layers, contains('${AvatarLook.start['face']}/hair_${AvatarLook.start['hair']}'));
  });

  testWidgets('tapping a hairstyle changes the coach and is remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    final data = defaults();
    await tester.pumpWidget(MaterialApp(home: CoachSettings(d: data, save: () => Store.save(data))));
    await tester.tap(find.bySemanticsLabel('Hair: Buzz cut'));
    await tester.pump();
    expect(layersIn(tester, find.byKey(const Key('coach-preview'))), contains(endsWith('hair_buzz')));
    expect(((Store.data['coach'] as Map)['look'] as Map)['hair'], 'buzz');
  });
}
