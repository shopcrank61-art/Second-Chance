import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Kokoro-82M on-device neural voice (Apache-2.0) via sherpa-onnx.
/// Model pack (~132 MB int8) downloads once on first use, opt-in, then
/// works fully offline with unlimited use. Until it is downloaded (or if
/// anything fails) the app falls back to the device voice, never silence.
///
/// Lexicon route is used (no espeak-ng / piper_phonemize), so no GPL
/// component ships. Trade-off: rare out-of-lexicon words may be skipped;
/// see VOICE-PLAN.md. Lee can approve the GPL phonemizer later if wanted.
class KokoroVoice {
  static const packUrl =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_0.tar.bz2';
  static const packDirName = 'kokoro-int8-multi-lang-v1_0';

  static const sidByVoiceId = <String, int>{
    'af_heart': 3,
    'af_bella': 2,
    'bf_emma': 21,
    'am_michael': 16,
    'am_adam': 11,
  };

  sherpa.OfflineTts? _tts;
  SendPort? _workerPort;
  bool _workerFailed = false;

  /// Last failure, shown in the UI instead of failing silently to robot voice.
  String? lastError;

  /// True when on Wi-Fi (wlan interface up), for the auto-prompt.
  static Future<bool> isOnWifi() async {
    try {
      final ifs = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      return ifs.any((i) => i.name.toLowerCase().contains('wlan'));
    } catch (_) {
      return false;
    }
  }
  final _player = AudioPlayer();

  /// Goes up on every speak and stop, so older work knows it is over.
  int _run = 0;
  Completer<void>? _playing;
  int _seq = 0;

  Future<Directory> _baseDir() async {
    final docs = await getApplicationSupportDirectory();
    return Directory('${docs.path}/kokoro');
  }

  static const vadUrl =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx';

  /// Silero VAD model for barge-in, fetched with the voice pack (~2 MB).
  static Future<String?> vadModelPath() async {
    final docs = await getApplicationSupportDirectory();
    final f = File('${docs.path}/kokoro/silero_vad.onnx');
    return f.existsSync() ? f.path : null;
  }

  /// Fetches the small model that lets people cut in by voice, if missing.
  static Future<void> ensureVadModel() async {
    if (await vadModelPath() != null) return;
    final target = File('${(await getApplicationSupportDirectory()).path}/kokoro/silero_vad.onnx');
    final part = File('${target.path}.part');
    final client = HttpClient();
    try {
      await target.parent.create(recursive: true);
      final res = await (await client.getUrl(Uri.parse(vadUrl))).close();
      if (res.statusCode != 200) {
        debugPrint('cut-in model: server said ${res.statusCode}');
        return;
      }
      await res.pipe(part.openWrite());
      await part.rename(target.path);
    } on IOException catch (e) {
      debugPrint('cut-in model not downloaded, Interrupt button still works: $e');
    } finally {
      client.close();
    }
  }

  Future<bool> isDownloaded() async {
    final base = await _baseDir();
    return File('${base.path}/$packDirName/model.int8.onnx').existsSync();
  }

  /// Downloads and unpacks the model pack. Reports 0..1 progress.
  Future<bool> download({void Function(double)? onProgress}) async {
    try {
      final base = await _baseDir();
      await base.create(recursive: true);
      final archiveFile = File('${base.path}/pack.tar.bz2');
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse(packUrl));
      final res = await req.close();
      if (res.statusCode != 200) {
        lastError = 'Download server said ${res.statusCode}. Try again on Wi-Fi.';
        return false;
      }
      final total = res.contentLength;
      var received = 0;
      final sink = archiveFile.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total * 0.8);
      }
      await sink.close();
      client.close();
      final bytes = await archiveFile.readAsBytes();
      final tar = BZip2Decoder().decodeBytes(bytes);
      final archive = TarDecoder().decodeBytes(tar);
      for (final file in archive) {
        final out = File('${base.path}/${file.name}');
        if (file.isFile) {
          await out.parent.create(recursive: true);
          await out.writeAsBytes(file.content as List<int>);
        }
      }
      await archiveFile.delete();
      await ensureVadModel();
      onProgress?.call(1);
      final ok = await isDownloaded();
      lastError = ok ? null : 'Download unpacked but model file is missing. Try again.';
      return ok;
    } catch (e) {
      lastError = 'Download failed: $e';
      return false;
    }
  }

  Future<bool> _ensureEngine() async {
    if (_tts != null) return true;
    if (!await isDownloaded()) return false;
    try {
      await sherpa.initBindingsAsync();
      final base = await _baseDir();
      final pack = '${base.path}/$packDirName';
      _tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
            model: '$pack/model.int8.onnx',
            voices: '$pack/voices.bin',
            tokens: '$pack/tokens.txt',
            lexicon: '$pack/lexicon-us-en.txt',
          ),
          numThreads: 2,
          debug: false,
        ),
        maxNumSentences: 1,
      ));
      lastError = null;
      return true;
    } catch (e) {
      _tts = null;
      lastError = 'Natural voice engine failed to start: $e';
      return false;
    }
  }

  /// Generates audio in a persistent background isolate so Kokoro never
  /// stalls the UI or listening. Falls back to main-isolate generation.
  Future<bool> _generateInIsolate(
      String text, int sid, double speed, String wav) async {
    if (_workerFailed) return false;
    try {
      if (_workerPort == null) {
        final base = await _baseDir();
        final pack = '${base.path}/$packDirName';
        final ready = ReceivePort();
        await Isolate.spawn(_kokoroWorker, [ready.sendPort, pack]);
        _workerPort = await ready.first
            .timeout(const Duration(seconds: 60)) as SendPort;
      }
      final reply = ReceivePort();
      _workerPort!.send([text, sid, speed, wav, reply.sendPort]);
      final ok = await reply.first.timeout(const Duration(seconds: 60));
      return ok == true;
    } catch (e) {
      _workerFailed = true;
      _workerPort = null;
      lastError = 'Natural voice background engine failed, using main: $e';
      return false;
    }
  }

  /// Speaks one sentence. Returns false if Kokoro is unavailable so the
  /// caller can fall back to the device voice for that sentence.
  Future<bool> speak(String text, {required String voiceId, double speed = 1.0}) async {
    if (text.trim().isEmpty) return true;
    if (!await isDownloaded()) return false;
    final run = ++_run;
    try {
      final tmp = await getTemporaryDirectory();
      final wav = '${tmp.path}/kokoro_${_seq++}.wav';
      final sid = sidByVoiceId[voiceId] ?? 3;
      var generated = await _generateInIsolate(text, sid, speed, wav);
      if (!generated) {
        if (!await _ensureEngine()) return false;
        final audio = _tts!.generate(text: text, sid: sid, speed: speed);
        sherpa.writeWave(
            filename: wav, samples: audio.samples, sampleRate: audio.sampleRate);
        generated = true;
      }
      if (run != _run) return true;
      final done = _playing = Completer<void>();
      final sub = _player.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      await _player.play(DeviceFileSource(wav));
      await done.future.timeout(const Duration(seconds: 60), onTimeout: () {});
      await sub.cancel();
      return true;
    } catch (e) {
      lastError = 'Natural voice failed while speaking: $e';
      return false;
    }
  }

  Future<void> stop() async {
    _run++;
    // The player reports no completion when stopped, so end the wait here.
    final playing = _playing;
    if (playing != null && !playing.isCompleted) playing.complete();
    await _player.stop();
  }
}

/// Background isolate entry: owns the OfflineTts so generation never
/// blocks the UI isolate. Receives [text, sid, speed, wavPath, replyPort].
void _kokoroWorker(List<dynamic> args) async {
  final ready = args[0] as SendPort;
  final pack = args[1] as String;
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  sherpa.OfflineTts? tts;
  await for (final msg in inbox) {
    final m = msg as List<dynamic>;
    final reply = m[4] as SendPort;
    try {
      if (tts == null) {
        await sherpa.initBindingsAsync();
        tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
          model: sherpa.OfflineTtsModelConfig(
            kokoro: sherpa.OfflineTtsKokoroModelConfig(
              model: '$pack/model.int8.onnx',
              voices: '$pack/voices.bin',
              tokens: '$pack/tokens.txt',
              lexicon: '$pack/lexicon-us-en.txt',
            ),
            numThreads: 4,
            debug: false,
          ),
          maxNumSentences: 1,
        ));
      }
      final audio = tts.generate(
          text: m[0] as String, sid: m[1] as int, speed: m[2] as double);
      sherpa.writeWave(
          filename: m[3] as String,
          samples: audio.samples,
          sampleRate: audio.sampleRate);
      reply.send(true);
    } catch (_) {
      reply.send(false);
    }
  }
}
