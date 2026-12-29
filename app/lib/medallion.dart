import 'dart:math';

import 'package:flutter/material.dart';

import 'content.dart';
import 'theme.dart';

/// Sobriety chip metals, by the last milestone earned.
class _Metal {
  final Color light, base, dark;
  const _Metal(this.light, this.base, this.dark);

  static const _steel = _Metal(Color(0xFFF3F6FC), Color(0xFFAFBCD4), Color(0xFF66758F));
  static const _byDays = <int, _Metal>{
    365: _Metal(Color(0xFFFFEFB8), Color(0xFFF4B63F), Color(0xFF9A6512)),
    180: _Metal(Color(0xFFBFE4FF), Color(0xFF4A98E8), Color(0xFF1C4F8F)),
    90: _Metal(Color(0xFFC5F5D8), Color(0xFF3DB87A), Color(0xFF16694A)),
    60: _Metal(Color(0xFFFFDDC2), Color(0xFFDE8748), Color(0xFF85431A)),
    30: _Metal(Color(0xFFFFCDC4), Color(0xFFE8604F), Color(0xFF8E2A25)),
  };

  static _Metal forDays(int days) =>
      _byDays.entries.where((e) => days >= e.key).firstOrNull?.value ?? _steel;
}

/// A struck recovery chip. The ridges around the rim fill in from the last
/// milestone to the next one.
class Medallion extends StatelessWidget {
  final int days;
  final double size;

  /// Full-size chips carry the inscription and the ridges that fill in.
  final bool detailed;
  final String? label;
  const Medallion({super.key, required this.days, this.size = 300, this.detailed = true, this.label});

  @override
  Widget build(BuildContext context) => Semantics(
        label: label ?? '$days days sober',
        child: CustomPaint(size: Size.square(size), painter: _MedallionPainter(days, detailed)),
      );
}

class _MedallionPainter extends CustomPainter {
  final int days;
  final bool detailed;
  _MedallionPainter(this.days, this.detailed);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final center = Offset(r, r);
    final metal = _Metal.forDays(days);
    final face = r * (detailed ? 0.86 : 0.94);
    Paint sheen(double radius, List<Color> colors) => Paint()
      ..shader = LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors)
          .createShader(Rect.fromCircle(center: center, radius: radius));

    if (detailed) {
      const ridges = 90;
      final lit = (milestoneProgress(days) * ridges).round();
      for (var i = 0; i < ridges; i++) {
        final a = -pi / 2 + 2 * pi * i / ridges;
        final dir = Offset(cos(a), sin(a));
        canvas.drawLine(
            center + dir * r * 0.9,
            center + dir * r * 0.985,
            Paint()
              ..color = i < lit ? Palette.brass : Palette.seam
              ..strokeWidth = r * 0.03
              ..strokeCap = StrokeCap.round);
      }
    }

    canvas.drawCircle(center, face, sheen(face, [metal.light, metal.base, metal.dark, metal.base]));
    canvas.drawCircle(center, face * 0.93, sheen(face, [metal.dark, metal.base, metal.light]));
    canvas.drawCircle(center, face * 0.91, sheen(face, [metal.base, metal.light, metal.base]));
    final well = face * (detailed ? 0.68 : 0.78);
    canvas.drawCircle(center, well * 1.03, sheen(well, [metal.dark, metal.light]));
    canvas.drawCircle(center, well, sheen(well, [metal.dark, metal.base]));

    if (detailed) {
      _inscribe(canvas, center, face * 0.79, 'One day at a time', metal, top: true);
      _inscribe(canvas, center, face * 0.79, 'Second Chance', metal, top: false);
    }
    _strike(canvas, center, well, metal);
  }

  TextPainter _text(String s, double fontSize, Paint paint) => TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(fontFamily: displayFont, fontSize: fontSize, height: 1, foreground: paint)),
        textDirection: TextDirection.ltr,
      )..layout();

  /// The day count, raised from the metal: highlight above, shadow below.
  void _strike(Canvas canvas, Offset center, double well, _Metal metal) {
    final small = !detailed;
    final number = small ? _shortMilestone(days) : '$days';
    var fontSize = well * 0.95;
    final fit = well * 1.55 / _text(number, fontSize, Paint()).width;
    fontSize *= min(1, fit);
    final lift = well * 0.018;
    void draw(Offset shift, Color color) {
      final t = _text(number, fontSize, Paint()..color = color);
      t.paint(canvas, center + shift - Offset(t.width / 2, t.height / 2 + (small ? 0 : well * 0.12)));
    }

    draw(Offset(lift * 2, lift * 2), metal.dark);
    draw(Offset(-lift, -lift), metal.light);
    draw(Offset.zero, Palette.midnight);
    if (small) return;
    final unit = _text(days == 1 ? 'day' : 'days', well * 0.24, Paint()..color = Palette.midnight);
    unit.paint(canvas, center + Offset(-unit.width / 2, well * 0.44));
  }

  void _inscribe(Canvas canvas, Offset center, double radius, String text, _Metal metal,
      {required bool top}) {
    final glyphs = [
      for (final ch in text.split('')) _text(ch, radius * 0.135, Paint()..color = Palette.midnight),
    ];
    final gap = radius * 0.012;
    final arc = glyphs.fold(0.0, (sum, g) => sum + g.width + gap) / radius;
    final sign = top ? 1 : -1;
    var a = (top ? -pi / 2 : pi / 2) - sign * arc / 2;
    for (final g in glyphs) {
      final half = (g.width + gap) / radius / 2;
      a += sign * half;
      canvas.save();
      canvas.translate(center.dx + cos(a) * radius, center.dy + sin(a) * radius);
      canvas.rotate(a + sign * pi / 2);
      g.paint(canvas, Offset(-g.width / 2, -g.height / 2));
      canvas.restore();
      a += sign * half;
    }
  }

  static String _shortMilestone(int days) => days < 30
      ? '${days}d'
      : days % 365 == 0
          ? '${days ~/ 365}y'
          : '${days ~/ 30}m';

  @override
  bool shouldRepaint(_MedallionPainter old) => old.days != days || old.detailed != detailed;
}

/// A medallion that takes a hammer blow each time [strikes] goes up.
class StruckMedallion extends StatefulWidget {
  final int days, strikes;
  const StruckMedallion({super.key, required this.days, required this.strikes});
  @override
  State<StruckMedallion> createState() => _StruckMedallionState();
}

class _StruckMedallionState extends State<StruckMedallion> with SingleTickerProviderStateMixin {
  late final _blow = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520), value: 1);

  @override
  void didUpdateWidget(StruckMedallion old) {
    super.didUpdateWidget(old);
    if (widget.strikes > old.strikes && !MediaQuery.disableAnimationsOf(context)) {
      _blow.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _blow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final size = min(box.maxWidth, 320.0);
        return AnimatedBuilder(
          animation: _blow,
          builder: (_, child) {
            final t = _blow.value;
            final ring = Curves.easeOut.transform(t);
            return Transform.scale(
              scale: 0.9 + 0.1 * Curves.elasticOut.transform(t),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: Palette.brass.withValues(alpha: 0.7 * (1 - ring)),
                        spreadRadius: 34 * ring, blurRadius: 24),
                  ],
                ),
                child: child,
              ),
            );
          },
          child: Medallion(days: widget.days, size: size),
        );
      });
}
