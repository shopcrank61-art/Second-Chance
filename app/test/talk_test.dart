import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:second_chance/living_portrait.dart';
import 'package:second_chance/main.dart';
import 'package:second_chance/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's microphone and loudspeaker, played by the test.
class FakePhone {
  static const _mic = 'plugin.csdcorp.com/speech_to_text';
  final WidgetTester tester;
  final spoken = <String>[];

  /// What happened, in order, to catch the coach talking into its own mic.
  final log = <String>[];
  int get timesListening => log.where((e) => e == 'listen').length;

  FakePhone(this.tester) {
    final files = Directory.systemTemp.createTempSync('talk_test');
    addTearDown(() => files.deleteSync(recursive: true));
    _mock('plugins.flutter.io/path_provider', (_) => files.path);
    _mock('xyz.luan/audioplayers', (call) {
      if (call.method == 'create') {
        _mock('xyz.luan/audioplayers/events/${call.arguments['playerId']}', (_) => null);
      }
      return null;
    });
    _mock('xyz.luan/audioplayers.global', (_) => null);
    _mock('com.llfbandit.record/messages', (_) => null);
    _mock('flutter_tts', (call) {
      if (call.method == 'speak') {
        spoken.add('${call.arguments is Map ? call.arguments['text'] : call.arguments}');
        log.add('speak');
      }
      return 1;
    });
    _mock(_mic, (call) {
      if (call.method != 'initialize') log.add(call.method);
      if (call.method == 'listen') scheduleMicrotask(() => _send('notifyStatus', 'listening'));
      return true;
    });
  }

  void _mock(String channel, Object? Function(MethodCall) answer) => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(MethodChannel(channel), (call) async => answer(call));

  Future<void> _send(String method, String arguments) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          _mic, const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)), (_) {});

  Future<void> _fromMic(String method, String arguments) async {
    await _send(method, arguments);
    await settle();
  }

  String _result(String words, {required bool finished}) => jsonEncode({
        'alternates': [
          {'recognizedWords': words, 'confidence': 0.9}
        ],
        'resultType': finished ? 2 : 0,
      });

  Future<void> hears(String words, {bool finished = true}) =>
      _fromMic('textRecognition', _result(words, finished: finished));

  /// Words that arrive while the person is still talking.
  Future<void> hearsPart(String words) async {
    await _send('textRecognition', _result(words, finished: false));
    await tester.pump();
  }

  Future<void> closesMic() async {
    await _fromMic('notifyStatus', 'notListening');
    await _fromMic('notifyStatus', 'doneNoResult');
  }

  Future<void> reports(String error) =>
      _fromMic('notifyError', jsonEncode({'errorMsg': error, 'permanent': true}));

  Future<void> settle() async {
    // The audio player finishes its shared setup in real time.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

Future<FakePhone> openApp(WidgetTester tester) async {
  final phone = FakePhone(tester);
  SharedPreferences.setMockInitialValues({});
  await Store.init();
  final coach = {...defaults()['coach'] as Map<String, dynamic>, 'offlineOnly': true, 'speak': false};
  await Store.save({...defaults(), 'coach': coach});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SecondChanceApp());
  return phone;
}

Future<FakePhone> startTalking(WidgetTester tester) async {
  final phone = await openApp(tester);
  await tester.tap(find.text('Coach').last);
  await phone.settle();
  expect(phone.timesListening, 1);
  return phone;
}

/// Leaves the coach, so no microphone or timer outlives the test.
Future<void> leave(WidgetTester tester, FakePhone phone) async {
  await tester.pumpWidget(const SizedBox());
  await phone.settle();
}

void main() {
  // Shared by every player, so it must not start inside one test's own clock.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers.global'), (_) async => null);
    await AudioPlayer.global.ensureInitialized();
  });

  testWidgets('one tap on Home or on the Coach tab starts a talk, every time', (tester) async {
    final phone = await openApp(tester);
    for (final button in ['Talk to Sam', 'Coach', 'Talk to Sam']) {
      final before = phone.timesListening;
      await tester.tap(find.text(button).last);
      await phone.settle();
      expect(phone.timesListening, before + 1);
      await phone.closesMic();
      expect(phone.timesListening, before + 2);
      expect(find.text('Stop'), findsOneWidget);
      await tester.tap(find.text('Home').last);
      await phone.settle();
    }
    await leave(tester, phone);
  });

  testWidgets('the coach is face to face in a talk, and makes room for crisis help', (tester) async {
    final phone = await startTalking(tester);
    expect(tester.widget<LivingPortrait>(find.byType(LivingPortrait)).listening, isTrue);
    expect(tester.getSize(find.byType(LivingPortrait)).height, greaterThan(200));
    await phone.hears('I want to die');
    expect(tester.getSize(find.byType(LivingPortrait)).height, lessThan(100));
    expect(find.text('Call 988'), findsOneWidget);
    await leave(tester, phone);
  });

  testWidgets('the talk goes back and forth with no taps in between', (tester) async {
    final phone = await startTalking(tester);
    for (var turn = 1; turn <= 3; turn++) {
      final before = phone.spoken.length;
      await phone.hears('I am having a rough day');
      expect(phone.spoken.length, greaterThan(before));
      expect(phone.log.last, 'listen');
      expect(phone.timesListening, turn + 1);
    }
    await leave(tester, phone);
  });

  testWidgets('taking time to think does not end the talk', (tester) async {
    final phone = await startTalking(tester);
    for (final quiet in [
      phone.closesMic,
      () => phone.reports('error_speech_timeout'),
      () => phone.reports('error_no_match'),
    ]) {
      final before = phone.timesListening;
      await quiet();
      await quiet();
      expect(phone.timesListening, before + 2);
    }
    expect(find.text('Stop'), findsOneWidget);
    await leave(tester, phone);
  });

  testWidgets('what was said is sent by itself, however the phone ends the listening', (tester) async {
    final phone = await startTalking(tester);
    for (final ending in <Future<void> Function()>[
      () async {},
      phone.closesMic,
      () => phone.reports('error_no_match'),
      () => phone.reports('error_client'),
      () => phone.hears('I had a rough day', finished: true),
    ]) {
      final before = phone.spoken.length;
      await phone.hearsPart('I had a rough day');
      await ending();
      await phone.settle();
      expect(phone.spoken.length, greaterThan(before));
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(phone.log.last, 'listen');
    }
    await leave(tester, phone);
  });

  testWidgets('trailing off in the middle of a sentence leaves time to finish it', (tester) async {
    final phone = await startTalking(tester);
    await phone.hearsPart('I wanted to call because');
    await tester.pump(const Duration(milliseconds: 1800));
    expect(phone.spoken, isEmpty);
    await phone.hearsPart('I wanted to call because I miss my brother');
    await phone.settle();
    expect(find.text('I wanted to call because I miss my brother'), findsOneWidget);
    expect(phone.spoken, isNotEmpty);
    await leave(tester, phone);
  });

  testWidgets('typing in the middle of a talk is answered out loud, off the mic', (tester) async {
    final phone = await startTalking(tester);
    phone.log.clear();
    await tester.enterText(find.byType(TextField), 'rough day');
    await tester.tap(find.byIcon(Icons.send));
    await phone.settle();
    expect(phone.log.takeWhile((e) => e != 'speak'), contains('cancel'));
    expect(phone.timesListening, 1);
    await leave(tester, phone);
  });

  testWidgets('a mic that keeps failing ends the talk and says so', (tester) async {
    final phone = await startTalking(tester);
    for (var i = 0; i < 4; i++) {
      await phone.reports('error_network');
    }
    expect(phone.timesListening, 4);
    expect(find.text('Talk'), findsOneWidget);
    expect(find.textContaining('error_network'), findsOneWidget);
    await leave(tester, phone);
  });

  testWidgets('the mic closes when the room has been empty for five minutes', (tester) async {
    final phone = await startTalking(tester);
    await tester.pump(const Duration(minutes: 5));
    await phone.settle();
    expect(find.text('Talk'), findsOneWidget);
    expect(find.textContaining('got quiet'), findsOneWidget);
    await leave(tester, phone);
  });
}
