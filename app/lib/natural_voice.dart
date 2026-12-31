import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;
import 'mouth_track.dart';

/// The voice that sounds like a person: Supertonic 3, run on the phone by
/// sherpa-onnx. One download (about 129 MB), then free and offline forever.
///
/// It reads plain text, so it has no word list to miss words from. Until it is
/// downloaded, or if it fails, the phone's own voice speaks.
class NaturalVoice {
  static const packUrl = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$_pack.tar.bz2';
  static const _pack = 'sherpa-onnx-supertonic-3-tts-int8-2026-05-11';

  /// The speaker inside the pack for each voice people can choose.
  static const speakers = <String, int>{
    'af_heart': 1, 'af_bella': 2, 'bf_emma': 0, 'am_michael': 8, 'am_adam': 9, //
  };

  /// How much of the download is done, null when nothing is downloading.
  /// Shared, so leaving the page neither stops nor doubles the download.
  static final progress = ValueNotifier<double?>(null);
  static final ready = ValueNotifier<bool>(false);
  static final problem = ValueNotifier<String?>(null);
  static Future<bool>? _download;

  // One for the whole app: the model takes too much memory to load per page.
  static Future<SendPort>? _worker;
  static int _clips = 0;

  AudioPlayer? _player;
  Completer<void>? _playing;

  static Future<Directory> _home() async => Directory('${(await getApplicationSupportDirectory()).path}/voice');

  /// Looks for the voice on the phone.
  static Future<bool> check() async => ready.value = Directory('${(await _home()).path}/$_pack').existsSync();

  static Future<bool> isOnWifi() async {
    try {
      final all = await NetworkInterface.list(type: InternetAddressType.IPv4);
      return all.any((i) => i.name.toLowerCase().startsWith('wlan'));
    } on SocketException catch (e) {
      debugPrint('could not look for Wi-Fi: ${e.message}');
      return false;
    }
  }

  static const _cutInUrl = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx';

  /// The small model that hears a person cutting in, null when not here yet.
  static Future<String?> cutInModel() async {
    final file = File('${(await _home()).path}/silero_vad.onnx');
    return file.existsSync() ? file.path : null;
  }

  /// Downloads the model for cutting in (about 2 MB), if missing.
  static Future<void> getCutInModel() async {
    if (await cutInModel() != null) return;
    final target = File('${(await _home()).path}/silero_vad.onnx');
    final part = File('${target.path}.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      await target.parent.create(recursive: true);
      final res = await (await client.getUrl(Uri.parse(_cutInUrl))).close();
      if (res.statusCode != HttpStatus.ok) {
        debugPrint('cut-in model: server said ${res.statusCode}');
        return;
      }
      await res.pipe(part.openWrite());
      await part.rename(target.path);
    } on IOException catch (e) {
      debugPrint('cut-in model not downloaded, Interrupt still works: $e');
    } finally {
      client.close();
    }
  }

  /// Downloads the voice, going on where an earlier try stopped.
  static Future<bool> download({String url = packUrl}) => _download ??= _fetch(url).whenComplete(() {
        _download = null;
        progress.value = null;
      });

  static Future<bool> _fetch(String url) async {
    progress.value = 0;
    problem.value = null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final home = await _home();
      await home.create(recursive: true);
      final part = File('${home.path}/$_pack.tar.bz2');
      final had = part.existsSync() ? part.lengthSync() : 0;
      final req = await client.getUrl(Uri.parse(url));
      if (had > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$had-');
      final res = await req.close();
      final resumed = res.statusCode == HttpStatus.partialContent;
      // Already whole: the last try stopped while unpacking.
      final whole = res.statusCode == HttpStatus.requestedRangeNotSatisfiable;
      if (!resumed && !whole && res.statusCode != HttpStatus.ok) {
        problem.value = 'The voice download server said ${res.statusCode}. Try again later.';
        return false;
      }
      if (!whole) {
        var got = resumed ? had : 0;
        final total = got + res.contentLength;
        final sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
        try {
          await for (final bytes in res.timeout(const Duration(seconds: 30))) {
            sink.add(bytes);
            got += bytes.length;
            if (res.contentLength > 0) progress.value = got / total * 0.9;
          }
        } finally {
          await sink.close();
        }
      }
      progress.value = 0.9;
      await _unpack(part, home);
      // The pack of the voice before version 1.3.1, about 150 MB.
      final old = Directory('${home.parent.path}/kokoro');
      if (old.existsSync()) await old.delete(recursive: true);
      return await check();
    } on IOException catch (e) {
      debugPrint('voice download stopped: $e');
      problem.value = 'The voice download stopped. It goes on from there next time.';
      return false;
    } on TimeoutException {
      problem.value = 'The voice download stopped. It goes on from there next time.';
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Unpacks off the screen's thread, and shows the result only when complete.
  static Future<void> _unpack(File archive, Directory home) async {
    final from = archive.path;
    final to = '${home.path}/unpacking';
    final leftover = Directory(to);
    if (leftover.existsSync()) await leftover.delete(recursive: true);
    try {
      await Isolate.run(() => extractFileToDisk(from, to, throwOnError: true));
      await Directory('$to/$_pack').rename('${home.path}/$_pack');
    } on ArchiveException catch (e) {
      throw FileSystemException('damaged download: ${e.message}', from);
    } finally {
      // Kept, a damaged file would fail again on every try.
      await archive.delete();
      if (leftover.existsSync()) await leftover.delete(recursive: true);
    }
  }

  static Future<SendPort> _start() async {
    final pack = '${(await _home()).path}/$_pack';
    final hello = ReceivePort();
    await Isolate.spawn(_speakInBackground, (hello.sendPort, pack));
    return await hello.first as SendPort;
  }

  Future<Object?> _ask(String text, {int sid = 0, double speed = 1, String wav = ''}) async {
    final port = await (_worker ??= _start());
    final answer = ReceivePort();
    port.send((text, sid, speed, wav, answer.sendPort));
    try {
      return await answer.first.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      _worker = null;
      return 'it took too long';
    } finally {
      answer.close();
    }
  }

  /// Loads the voice before the first words are needed.
  Future<void> warmUp() async {
    if (await check()) await _ask('');
  }

  /// Turns [text] into a sound file. Null when the phone's voice must speak.
  Future<String?> prepare(String text, {required String voiceId, double speed = 1}) async {
    if (!await check()) return null;
    final wav = '${(await getTemporaryDirectory()).path}/coach_${_clips++}.wav';
    final failure = await _ask(text, sid: speakers[voiceId] ?? speakers.values.first, speed: speed, wav: wav);
    if (failure == null) return wav;
    debugPrint('natural voice failed: $failure');
    problem.value = 'The natural voice did not work this time: $failure.';
    return null;
  }

  MouthTrack? _track;
  Duration _heard = Duration.zero;
  final _sinceHeard = Stopwatch();

  /// The mouth for the sound playing now. Null when there is none to follow.
  MouthShape? get mouth => _track?.at(_heard + _sinceHeard.elapsed);

  Future<void> _followSound(String wav) async {
    try {
      _track = MouthTrack.fromWav(await File(wav).readAsBytes());
    } on FormatException catch (e) {
      debugPrint('no mouth movement for $wav: ${e.message}');
    }
  }

  /// Plays a prepared file. Done at its end, or when stopped.
  Future<void> play(String wav) async {
    final player = _player ??= AudioPlayer();
    final done = _playing = Completer<void>();
    final end = player.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    final progress = player.onPositionChanged.listen((position) {
      _heard = position;
      _sinceHeard
        ..reset()
        ..start();
    });
    try {
      await _followSound(wav);
      await player.play(DeviceFileSource(wav));
      if (done.isCompleted) await player.stop();
      await done.future.timeout(const Duration(seconds: 60));
    } on TimeoutException {
      debugPrint('the player never reported the end of $wav');
    } finally {
      _track = null;
      _heard = Duration.zero;
      _sinceHeard
        ..stop()
        ..reset();
      await end.cancel();
      await progress.cancel();
      await File(wav).delete();
    }
  }

  /// Throws away a sound file that will not be played.
  Future<void> discard(String wav) async {
    final file = File(wav);
    if (file.existsSync()) await file.delete();
  }

  Future<void> stop() async {
    // The player reports no completion when stopped, so end the wait here.
    final playing = _playing;
    if (playing != null && !playing.isCompleted) playing.complete();
    await _player?.stop();
  }
}

/// Cuts the silence around speech down to a breath, so sentences follow each
/// other the way a person says them, without touching the words themselves.
Float32List trimSilence(Float32List sound, int sampleRate) {
  const quiet = 0.008;
  final first = sound.indexWhere((s) => s.abs() > quiet);
  if (first < 0) return sound;
  final last = sound.lastIndexWhere((s) => s.abs() > quiet);
  final from = first - sampleRate * 120 ~/ 1000;
  final to = last + sampleRate * 200 ~/ 1000;
  return Float32List.sublistView(sound, from < 0 ? 0 : from, to > sound.length ? sound.length : to);
}

/// Owns the voice in its own isolate, so making speech never freezes the
/// screen. Answers each request with null, or with what went wrong.
Future<void> _speakInBackground((SendPort, String) start) async {
  final (hello, pack) = start;
  final inbox = ReceivePort();
  hello.send(inbox.sendPort);
  sherpa.OfflineTts? voice;
  await for (final message in inbox) {
    final (text, sid, speed, wav, answer) = message as (String, int, double, String, SendPort);
    try {
      if (voice == null) {
        await sherpa.initBindingsAsync();
        voice = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
          model: sherpa.OfflineTtsModelConfig(
            supertonic: sherpa.OfflineTtsSupertonicModelConfig(
              durationPredictor: '$pack/duration_predictor.int8.onnx',
              textEncoder: '$pack/text_encoder.int8.onnx',
              vectorEstimator: '$pack/vector_estimator.int8.onnx',
              vocoder: '$pack/vocoder.int8.onnx',
              ttsJson: '$pack/tts.json',
              unicodeIndexer: '$pack/unicode_indexer.bin',
              voiceStyle: '$pack/voice.bin',
            ),
            numThreads: 4,
            debug: false,
          ),
        ));
      }
      if (text.isNotEmpty) {
        final sound = voice.generateWithConfig(
            text: text,
            config: sherpa.OfflineTtsGenerationConfig(sid: sid, speed: speed, numSteps: 5, extra: const {'lang': 'en'}));
        if (sound.samples.isEmpty) {
          answer.send('no sound came out');
          continue;
        }
        sherpa.writeWave(
            filename: wav, samples: trimSilence(sound.samples, sound.sampleRate), sampleRate: sound.sampleRate);
      }
      answer.send(null);
    } on Exception catch (e) {
      answer.send('$e');
    }
  }
}
