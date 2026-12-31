import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/living_portrait.dart';
import 'package:second_chance/mouth_track.dart';
import 'package:second_chance/portrait.dart';

/// A sound file with a steady tone for each loudness, 400 ms each.
Uint8List tones(List<double> loudness, {double pitch = 200, int rate = 44100}) {
  final each = rate * 400 ~/ 1000;
  final data = ByteData(44 + each * loudness.length * 2);
  void tag(int at, String s) {
    for (final (i, c) in s.codeUnits.indexed) {
      data.setUint8(at + i, c);
    }
  }

  tag(0, 'RIFF');
  tag(8, 'WAVEfmt ');
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  for (var i = 0; i < each * loudness.length; i++) {
    final sample = sin(2 * pi * pitch * i / rate) * loudness[i ~/ each] * 32000;
    data.setInt16(44 + i * 2, sample.round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('the mouth opens with the sound and closes with the silence', () {
    double openAt(MouthTrack track, int ms) => track.at(Duration(milliseconds: ms)).open;
    for (final volume in [1.0, 0.1]) {
      final track = MouthTrack.fromWav(tones([volume, 0, volume]));
      expect(openAt(track, 300), greaterThan(0.8));
      expect(openAt(track, 700), lessThan(0.05));
      expect(openAt(track, 1100), greaterThan(0.8));
      expect(openAt(track, 5000), 0);
    }
    expect(openAt(MouthTrack.fromWav(tones([1], pitch: 5000)), 300), lessThan(0.4), reason: 'a hissing s');
    expect(() => MouthTrack.fromWav(Uint8List(10)), throwsFormatException);
  });

  test('every picture has a face to move', () {
    final faces = jsonDecode(File('assets/people/faces.json').readAsStringSync()) as Map;
    for (final person in Person.all) {
      for (final outfit in person.outfits.keys) {
        expect(faces['${person.id}_$outfit'], hasLength(24), reason: '${person.id}_$outfit');
      }
    }
  });

  testWidgets('she moves her lips when she talks, and holds still when motion is off', (tester) async {
    var shape = MouthShape.closed;
    Future<void> show({bool still = false}) async {
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: SizedBox.square(dimension: 400, child: RepaintBoundary(
            key: const Key('face'),
            child: LivingPortrait(look: CoachLook('woman1', 'leather'), label: 'Sam', listening: false, mouth: () => shape),
          ))),
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump();
      await tester.pump();
    }

    Future<Uint8List> picture() async => (await tester.runAsync(() async {
          final face = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('face')));
          final image = await face.toImage();
          return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
        }))!;

    double change(Uint8List a, Uint8List b, Rect part) {
      var sum = 0;
      for (var y = part.top.toInt(); y < part.bottom; y++) {
        for (var x = part.left.toInt(); x < part.right; x++) {
          sum += (a[(y * 400 + x) * 4] - b[(y * 400 + x) * 4]).abs();
        }
      }
      return sum / (part.width * part.height);
    }

    final points = (jsonDecode(File('assets/people/faces.json').readAsStringSync()) as Map)['woman1_leather'] as List;
    final lips = Rect.fromCenter(center: Offset(points[4] * 400, points[5] * 400), width: 40, height: 24);

    await show();
    final closed = await picture();
    shape = const MouthShape(1, 0);
    await tester.pump(const Duration(milliseconds: 16));
    final open = await picture();
    expect(change(closed, open, lips), greaterThan(15));
    expect(change(closed, open, const Rect.fromLTWH(0, 0, 60, 60)), lessThan(1));

    await show(still: true);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
