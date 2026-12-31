import 'dart:math';
import 'dart:typed_data';

/// How a mouth is held: [open] from 0 (closed) to 1, and [wide] from -1
/// (rounded, "oo") to 1 (spread, "ee").
class MouthShape {
  final double open;
  final double wide;
  const MouthShape(this.open, this.wide);
  static const closed = MouthShape(0, 0);

  /// Talking with no sound to follow, for the phone's own voice.
  factory MouthShape.guess(double seconds) {
    final syllable = max(0.0, sin(seconds * 2 * pi * 2.1) * 0.6 + sin(seconds * 2 * pi * 3.4 + 1) * 0.4);
    final phrase = 0.65 + 0.35 * sin(seconds * 1.7);
    return MouthShape(syllable * phrase * 0.8, sin(seconds * 5.3) * 0.5);
  }
}

/// The mouth for every moment of a spoken sentence, read from its sound.
class MouthTrack {
  static const _step = 20;
  final List<MouthShape> _shapes;
  MouthTrack._(this._shapes);

  /// Reads a 16-bit, one channel sound file, the kind the natural voice makes.
  factory MouthTrack.fromWav(Uint8List wav) {
    final data = ByteData.sublistView(wav);
    String tag(int at) => String.fromCharCodes(wav, at, at + 4);
    if (wav.length < 44 || tag(0) != 'RIFF' || data.getUint16(22, Endian.little) != 1 ||
        data.getUint16(34, Endian.little) != 16 || tag(36) != 'data') {
      throw const FormatException('not a 16-bit one channel sound file');
    }
    final window = data.getUint32(24, Endian.little) * _step ~/ 1000;
    final count = (wav.length - 44) ~/ 2;
    final loudness = <double>[];
    final hiss = <double>[];
    for (var from = 0; from + window <= count; from += window) {
      var energy = 0.0;
      var crossings = 0;
      var before = 0;
      for (var i = from; i < from + window; i++) {
        final sample = data.getInt16(44 + i * 2, Endian.little);
        energy += sample * sample;
        if ((sample < 0) != (before < 0)) crossings++;
        before = sample;
      }
      loudness.add(sqrt(energy / window));
      hiss.add(crossings * 1000 / _step / 2);
    }
    if (loudness.isEmpty) return MouthTrack._(const []);
    final sorted = [...loudness]..sort();
    // Measured against the sentence itself, so quiet voices move as much.
    final loud = max(sorted[(sorted.length * 0.95).floor()], 1.0);
    final shapes = <MouthShape>[];
    var open = 0.0;
    var wide = 0.0;
    for (var i = 0; i < loudness.length; i++) {
      final level = ((loudness[i] / loud - 0.08) / 0.92).clamp(0.0, 1.0);
      // Hissing sounds like "s" are loud but made with the teeth together.
      final toothy = ((hiss[i] - 1800) / 2500).clamp(0.0, 1.0);
      final target = pow(level, 0.7) * (1 - 0.75 * toothy);
      open += (target - open) * (target > open ? 0.6 : 0.4);
      wide += (((hiss[i] - 700) / 1100).clamp(-1.0, 1.0) * level - wide) * 0.35;
      shapes.add(MouthShape(open, wide));
    }
    return MouthTrack._(shapes);
  }

  MouthShape at(Duration position) {
    final place = position.inMicroseconds / (_step * 1000);
    final i = place.floor();
    if (i < 0 || i >= _shapes.length) return MouthShape.closed;
    final next = i + 1 < _shapes.length ? _shapes[i + 1] : MouthShape.closed;
    final part = place - i;
    return MouthShape(_shapes[i].open + (next.open - _shapes[i].open) * part,
        _shapes[i].wide + (next.wide - _shapes[i].wide) * part);
  }
}
