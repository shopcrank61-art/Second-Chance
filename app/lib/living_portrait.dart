import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'mouth_track.dart';
import 'portrait.dart';

/// How a face is held at one moment.
class FacePose {
  final MouthShape mouth;
  final double blink;
  final double tilt;
  final double nod;
  final double breath;
  const FacePose({required this.mouth, required this.blink, required this.tilt, required this.nod, required this.breath});

  /// A living face after [seconds]: it breathes, blinks and sways. With
  /// [attention], from 0 to 1, it leans in and nods like someone listening.
  factory FacePose.at(double seconds, {required double attention, required MouthShape mouth}) {
    final turn = seconds ~/ _blinkEvery;
    final blinkAt = 0.5 + Random(turn).nextDouble() * (_blinkEvery - 1);
    final since = seconds - turn * _blinkEvery - blinkAt;
    final blink = since < 0 || since > 0.26
        ? 0.0
        : since < 0.09
            ? since / 0.09
            : 1 - (since - 0.09) / 0.17;
    final nodding = seconds % 5.2;
    final yes = nodding < 1.3 ? pow(sin(nodding / 1.3 * 2 * pi), 2) * (1 - nodding / 2.6) : 0.0;
    return FacePose(
      mouth: mouth,
      blink: Curves.easeInOut.transform(blink.clamp(0.0, 1.0)),
      tilt: 0.014 * sin(seconds * 0.55) + 0.008 * sin(seconds * 1.27 + 1) + 0.03 * attention,
      nod: 0.003 * sin(seconds * 0.9) + 0.014 * yes * attention + 0.004 * mouth.open,
      breath: 0.006 * sin(seconds * 1.5),
    );
  }

  static const _blinkEvery = 3.6;
}

/// The coach, moving: the lips follow [mouth], and the face pays attention
/// while [listening]. A still picture for people who turned motion off.
class LivingPortrait extends StatefulWidget {
  final CoachLook look;
  final String label;
  final bool listening;
  final MouthShape Function() mouth;
  const LivingPortrait({super.key, required this.look, required this.label, required this.listening, required this.mouth});

  @override
  State<LivingPortrait> createState() => _LivingPortraitState();
}

class _LivingPortraitState extends State<LivingPortrait> with SingleTickerProviderStateMixin {
  static Future<(ui.FragmentProgram, Map<String, dynamic>)>? _parts;
  final _pose = ValueNotifier<FacePose?>(null);
  late final Ticker _ticker = createTicker(_move);
  ui.FragmentShader? _shader;
  List<double> _points = const [];
  ui.Image? _photo;
  Duration _last = Duration.zero;
  double _attention = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LivingPortrait old) {
    super.didUpdateWidget(old);
    if (old.look.asset != widget.look.asset) _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  Future<void> _load() async {
    final look = widget.look;
    final (program, faces) = await (_parts ??= (
      ui.FragmentProgram.fromAsset('shaders/living_face.frag'),
      rootBundle.loadString('assets/people/faces.json').then((s) => jsonDecode(s) as Map<String, dynamic>),
    ).wait);
    final bytes = await rootBundle.load(look.asset);
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(bytes));
    final photo = (await codec.getNextFrame()).image;
    codec.dispose();
    if (!mounted || look.asset != widget.look.asset) return photo.dispose();
    setState(() {
      _photo?.dispose();
      _photo = photo;
      _points = [for (final n in faces['${look.person.id}_${look.outfit}'] as List) (n as num).toDouble()];
      _shader ??= program.fragmentShader();
    });
    _run();
  }

  void _run() {
    final move = _photo != null && !MediaQuery.disableAnimationsOf(context);
    if (move && !_ticker.isActive) _ticker.start();
    if (!move && _ticker.isActive) _ticker.stop();
  }

  void _move(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final target = widget.listening ? 1.0 : 0.0;
    _attention += (target - _attention) * (1 - exp(-3 * max(passed, 0)));
    _pose.value = FacePose.at(elapsed.inMicroseconds / 1e6, attention: _attention, mouth: widget.mouth());
  }

  @override
  void dispose() {
    _ticker.dispose();
    _pose.dispose();
    _shader?.dispose();
    _photo?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    if (photo == null || !_ticker.isActive) {
      return Image.asset(widget.look.asset,
          fit: BoxFit.cover, alignment: Alignment.topCenter, gaplessPlayback: true, semanticLabel: widget.label);
    }
    return Semantics(
      image: true,
      label: widget.label,
      child: RepaintBoundary(
          child: CustomPaint(size: Size.infinite, painter: _FacePainter(_shader!, photo, _points, _pose))),
    );
  }
}

class _FacePainter extends CustomPainter {
  final ui.FragmentShader shader;
  final ui.Image photo;
  final List<double> points;
  final ValueNotifier<FacePose?> pose;
  _FacePainter(this.shader, this.photo, this.points, this.pose) : super(repaint: pose);

  @override
  void paint(Canvas canvas, Size size) {
    final now = pose.value;
    if (now == null) return;
    final side = max(size.width, size.height);
    final values = [
      side, side, ...points,
      now.mouth.open, now.mouth.wide, now.blink, now.tilt, now.nod, now.breath,
    ];
    for (final (i, v) in values.indexed) {
      shader.setFloat(i, v);
    }
    shader.setImageSampler(0, photo, filterQuality: FilterQuality.medium);
    canvas.clipRect(Offset.zero & size);
    canvas.translate((size.width - side) / 2, 0);
    canvas.drawRect(Offset.zero & Size.square(side), Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.photo != photo || old.points != points;
}
