import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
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
  final _player = AudioPlayer();
  bool _stopRequested = false;
  int _seq = 0;

  Future<Directory> _baseDir() async {
    final docs = await getApplicationSupportDirectory();
    return Directory('${docs.path}/kokoro');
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
      if (res.statusCode != 200) return false;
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
      onProgress?.call(1);
      return await isDownloaded();
    } catch (_) {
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
      return true;
    } catch (_) {
      _tts = null;
      return false;
    }
  }

  /// Speaks one sentence. Returns false if Kokoro is unavailable so the
  /// caller can fall back to the device voice for that sentence.
  Future<bool> speak(String text, {required String voiceId, double speed = 1.0}) async {
    if (text.trim().isEmpty) return true;
    if (!await _ensureEngine()) return false;
    _stopRequested = false;
    try {
      final audio = _tts!.generate(
        text: text,
        sid: sidByVoiceId[voiceId] ?? 3,
        speed: speed,
      );
      if (_stopRequested) return true;
      final tmp = await getTemporaryDirectory();
      final wav = '${tmp.path}/kokoro_${_seq++}.wav';
      sherpa.writeWave(
          filename: wav, samples: audio.samples, sampleRate: audio.sampleRate);
      final done = Completer<void>();
      final sub = _player.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      await _player.play(DeviceFileSource(wav));
      await done.future.timeout(const Duration(seconds: 60), onTimeout: () {});
      await sub.cancel();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    _stopRequested = true;
    await _player.stop();
  }
}
