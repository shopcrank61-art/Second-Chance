import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'natural_voice.dart';

/// Tells a person cutting in from the coach's own voice coming back through
/// the microphone. It learns how loud that echo is, then wants speech that is
/// clearly louder and lasts. Each call is one window of 32 milliseconds.
class CutInGate {
  static const _learning = 40, _lasting = 12;
  static const _faintest = 0.02, _louder = 2.0, _forget = 0.995;
  double _echo = 0;
  int _heardCoach = 0;
  int _streak = 0;

  bool hears({required double loudness, required bool voice, required bool coachTalking}) {
    if (!coachTalking) {
      _streak = 0;
      return false;
    }
    final needed = max(_faintest, _echo * _louder);
    if (++_heardCoach <= _learning || loudness <= needed) {
      _echo = max(loudness, _echo * _forget);
      _streak = max(0, _streak - 1);
      return false;
    }
    if (voice) _streak++;
    return _streak >= _lasting;
  }
}

/// Lets a person cut the coach off by talking. The Interrupt button does the
/// same when the microphone or the speech detector is not available.
class BargeInListener {
  static const _window = 512;
  final _recorder = AudioRecorder();
  sherpa.VoiceActivityDetector? _detector;
  StreamSubscription<Uint8List>? _sub;
  bool _active = false;

  /// Goes up on every start and stop, so a start that was overtaken lets go.
  int _run = 0;

  /// True while the coach can be cut off by voice.
  bool get active => _active;

  Future<void> start({required bool Function() coachTalking, required void Function() onBargeIn}) async {
    if (_active) return;
    final run = ++_run;
    try {
      final model = await NaturalVoice.cutInModel();
      if (model == null) return;
      await sherpa.initBindingsAsync();
      if (run != _run || !await _recorder.hasPermission()) return;
      final stream = await _recorder.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
        // Taking over the sound would pause the coach in the middle of a word.
        audioInterruption: AudioInterruptionMode.none,
        androidConfig: AndroidRecordConfig(
          audioSource: AndroidAudioSource.voiceCommunication,
          manageBluetooth: false,
        ),
      ));
      if (run != _run) {
        await _recorder.stop();
        return;
      }
      final detector = _detector = sherpa.VoiceActivityDetector(
        config: sherpa.VadModelConfig(
          sileroVad: sherpa.SileroVadModelConfig(
              model: model, threshold: 0.6, minSilenceDuration: 0.5, minSpeechDuration: 0.25, windowSize: _window),
          sampleRate: 16000,
          numThreads: 1,
          debug: false,
        ),
        bufferSizeInSeconds: 5,
      );
      _active = true;
      final gate = CutInGate();
      final pending = <double>[];
      _sub = stream.listen((bytes) {
        if (!_active) return;
        final samples = ByteData.sublistView(bytes);
        for (var i = 0; i + 1 < bytes.length; i += 2) {
          pending.add(samples.getInt16(i, Endian.little) / 32768.0);
        }
        while (pending.length >= _window) {
          final window = Float32List.fromList(pending.sublist(0, _window));
          pending.removeRange(0, _window);
          detector.acceptWaveform(window);
          final loudness = sqrt(window.fold<double>(0, (sum, s) => sum + s * s) / _window);
          if (gate.hears(loudness: loudness, voice: detector.isDetected(), coachTalking: coachTalking())) {
            stop();
            onBargeIn();
            return;
          }
        }
      }, onError: (Object e) {
        debugPrint('cut-in microphone failed: $e');
        stop();
      });
    } on PlatformException catch (e) {
      debugPrint('cut-in not available, Interrupt still works: ${e.code}');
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
    } on PlatformException catch (e) {
      debugPrint('cut-in microphone did not stop: ${e.code}');
    }
    _detector?.free();
    _detector = null;
  }
}
