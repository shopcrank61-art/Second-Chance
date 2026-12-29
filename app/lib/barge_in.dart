import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'kokoro_voice.dart';

/// Silero VAD barge-in: mic frames run through sherpa-onnx while the coach
/// speaks. Sustained speech (minSpeechDuration 0.25s, threshold 0.6) stops
/// the coach mid-sentence, like interrupting a best friend. Echo guard:
/// ignore the first 400ms of coach audio; echo cancellation on the mic.
/// Tap Interrupt stays as fallback. Any failure is silent no-op.
class BargeInListener {
  final _recorder = AudioRecorder();
  sherpa.VoiceActivityDetector? _vad;
  StreamSubscription<Uint8List>? _sub;
  bool _active = false;

  /// Goes up on every start and stop, so a start that was overtaken lets go.
  int _run = 0;

  /// True while the coach can be cut off by voice.
  bool get active => _active;

  Future<void> start({required void Function() onBargeIn}) async {
    if (_active) return;
    final run = ++_run;
    try {
      final model = await KokoroVoice.vadModelPath();
      if (model == null) return; // VAD model not downloaded yet
      await sherpa.initBindingsAsync();
      if (run != _run) return;
      _vad = sherpa.VoiceActivityDetector(
        config: sherpa.VadModelConfig(
          sileroVad: sherpa.SileroVadModelConfig(
            model: model,
            threshold: 0.6,
            minSilenceDuration: 0.5,
            minSpeechDuration: 0.25,
            windowSize: 512,
          ),
          sampleRate: 16000,
          numThreads: 1,
          debug: false,
        ),
        bufferSizeInSeconds: 5,
      );
      if (!await _recorder.hasPermission()) return;
      final stream = await _recorder.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
        // Android's own echo canceller for calls, so the coach does not hear itself.
        androidConfig: AndroidRecordConfig(audioSource: AndroidAudioSource.voiceCommunication),
      ));
      if (run != _run) {
        await _recorder.stop();
        return;
      }
      _active = true;
      final started = DateTime.now();
      var pending = <double>[];
      _sub = stream.listen((bytes) {
        if (!_active) return;
        // Echo guard: coach audio onset must not trigger itself.
        if (DateTime.now().difference(started).inMilliseconds < 400) return;
        final bd = ByteData.sublistView(bytes);
        for (var i = 0; i + 1 < bytes.length; i += 2) {
          pending.add(bd.getInt16(i, Endian.little) / 32768.0);
        }
        while (pending.length >= 512) {
          final window = Float32List.fromList(pending.sublist(0, 512));
          pending = pending.sublist(512);
          try {
            _vad?.acceptWaveform(window);
            if (_vad?.isDetected() ?? false) {
              stop();
              onBargeIn();
              return;
            }
          } catch (_) {
            stop();
            return;
          }
        }
      }, onError: (_) => stop());
    } catch (_) {
      await stop();
    }
  }

  Future<void> stop() async {
    _run++;
    _active = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await _recorder.stop();
    } catch (_) {}
    try {
      _vad?.free();
    } catch (_) {}
    _vad = null;
  }
}
