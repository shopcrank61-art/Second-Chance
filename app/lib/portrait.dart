import 'package:flutter/material.dart';

/// Built-in human portrait for the coach companion. Drawn locally, free,
/// no generated images and no network. The user designs a person: skin tone,
/// hair style and color, shirt, glasses, beard.
class CoachPortrait extends StatelessWidget {
  final Map<String, dynamic> coach;
  final double size;
  const CoachPortrait({super.key, required this.coach, this.size = 96});

  static const skins = [0xFFFFDFC4, 0xFFF0C8A0, 0xFFD9A066, 0xFFB07B4F, 0xFF7C4A2D, 0xFF4E2E1E];
  static const hairColors = [0xFF2B2118, 0xFF5A3A1E, 0xFFB07B2E, 0xFFE8C87A, 0xFF9E9E9E, 0xFFB33A2B, 0xFF3E6FB0];
  static const shirts = [0xFF0E7C66, 0xFF33526B, 0xFF7A3B4F, 0xFFB07B2E, 0xFF4A4E69, 0xFF22223B];
  static const hairStyles = ['Short', 'Long', 'Curly', 'Bun', 'Buzz', 'Bald'];

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.18),
      child: CustomPaint(size: Size(size, size), painter: _PortraitPainter(coach)),
    );
  }
}

class _PortraitPainter extends CustomPainter {
  final Map<String, dynamic> c;
  _PortraitPainter(this.c);

  Color pick(List<int> options, String key, int fallback) {
    final i = (c[key] as num?)?.toInt() ?? fallback;
    return Color(options[i.clamp(0, options.length - 1)]);
  }

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final skin = pick(CoachPortrait.skins, 'skin', 1);
    final hair = pick(CoachPortrait.hairColors, 'hairColor', 0);
    final shirt = pick(CoachPortrait.shirts, 'shirt', 0);
    final style = c['hairStyle'] as String? ?? 'Short';
    final p = Paint()..style = PaintingStyle.fill;

    // background
    p.color = const Color(0xFFDCEFE8);
    canvas.drawRect(Offset.zero & s, p);
    p.color = const Color(0xFFBFE3D6);
    canvas.drawCircle(Offset(w * 0.82, h * 0.16), w * 0.22, p);

    // long hair behind shoulders
    if (style == 'Long') {
      p.color = hair;
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(w * 0.24, h * 0.14, w * 0.52, h * 0.72), Radius.circular(w * 0.2)),
          p);
    }
    // shoulders / shirt
    p.color = shirt;
    canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTWH(w * 0.14, h * 0.74, w * 0.72, h * 0.3),
            topLeft: Radius.circular(w * 0.24), topRight: Radius.circular(w * 0.24)),
        p);
    // neck
    p.color = skin;
    canvas.drawRect(Rect.fromLTWH(w * 0.44, h * 0.6, w * 0.12, h * 0.18), p);
    // ears
    canvas.drawCircle(Offset(w * 0.315, h * 0.44), w * 0.045, p);
    canvas.drawCircle(Offset(w * 0.685, h * 0.44), w * 0.045, p);
    // face
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.32, h * 0.18, w * 0.36, h * 0.48), Radius.circular(w * 0.17)),
        p);
    // beard
    if (c['beard'] == true) {
      p.color = hair.withValues(alpha: 0.9);
      canvas.drawArc(Rect.fromLTWH(w * 0.34, h * 0.4, w * 0.32, h * 0.3), 0.15, 2.85, false,
          Paint()..style = PaintingStyle.stroke..strokeWidth = w * 0.07..color = p.color);
    }
    // hair
    p.color = hair;
    switch (style) {
      case 'Short':
        canvas.drawArc(Rect.fromLTWH(w * 0.305, h * 0.1, w * 0.39, h * 0.34), 3.14, 3.14, true, p);
        break;
      case 'Long':
        canvas.drawArc(Rect.fromLTWH(w * 0.3, h * 0.09, w * 0.4, h * 0.36), 3.14, 3.14, true, p);
        break;
      case 'Curly':
        for (final o in [0.36, 0.45, 0.54, 0.63]) {
          canvas.drawCircle(Offset(w * o, h * 0.2), w * 0.085, p);
        }
        canvas.drawCircle(Offset(w * 0.33, h * 0.3), w * 0.07, p);
        canvas.drawCircle(Offset(w * 0.67, h * 0.3), w * 0.07, p);
        break;
      case 'Bun':
        canvas.drawCircle(Offset(w * 0.5, h * 0.1), w * 0.09, p);
        canvas.drawArc(Rect.fromLTWH(w * 0.31, h * 0.12, w * 0.38, h * 0.3), 3.14, 3.14, true, p);
        break;
      case 'Buzz':
        canvas.drawArc(Rect.fromLTWH(w * 0.325, h * 0.15, w * 0.35, h * 0.28), 3.14, 3.14, true,
            Paint()..color = hair.withValues(alpha: 0.55));
        break;
      case 'Bald':
        break;
    }
    // eyes
    p.color = const Color(0xFF26221F);
    canvas.drawCircle(Offset(w * 0.435, h * 0.42), w * 0.022, p);
    canvas.drawCircle(Offset(w * 0.565, h * 0.42), w * 0.022, p);
    // brows
    final brow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.014
      ..strokeCap = StrokeCap.round
      ..color = hair;
    canvas.drawLine(Offset(w * 0.4, h * 0.375), Offset(w * 0.47, h * 0.37), brow);
    canvas.drawLine(Offset(w * 0.53, h * 0.37), Offset(w * 0.6, h * 0.375), brow);
    // nose + smile
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.013
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF8A5A3B);
    canvas.drawLine(Offset(w * 0.5, h * 0.45), Offset(w * 0.49, h * 0.52), line);
    canvas.drawArc(Rect.fromLTWH(w * 0.43, h * 0.5, w * 0.14, h * 0.1), 0.3, 2.5, false, line);
    // cheeks
    p.color = const Color(0x33E88B6D);
    canvas.drawCircle(Offset(w * 0.4, h * 0.52), w * 0.035, p);
    canvas.drawCircle(Offset(w * 0.6, h * 0.52), w * 0.035, p);
    // glasses
    if (c['glasses'] == true) {
      final g = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.016
        ..color = const Color(0xFF333333);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.375, h * 0.385, w * 0.11, h * 0.085),
              Radius.circular(w * 0.03)), g);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.515, h * 0.385, w * 0.11, h * 0.085),
              Radius.circular(w * 0.03)), g);
      canvas.drawLine(Offset(w * 0.485, h * 0.42), Offset(w * 0.515, h * 0.42), g);
    }
  }

  @override
  bool shouldRepaint(covariant _PortraitPainter old) => old.c != c;
}
