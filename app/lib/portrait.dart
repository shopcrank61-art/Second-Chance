import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// One picture in the stack that makes a person, tinted when it has a color.
class AvatarLayer {
  final String asset;
  final Color? tint;
  const AvatarLayer(this.asset, [this.tint]);
}

/// How the coach looks: one choice for each part in [choices].
///
/// The pictures ship with the app, so any person can be designed offline and
/// for free. Hair, beards and clothes are stored in grey and tinted here.
class AvatarLook {
  static const start = <String, Object>{
    'face': 5, 'skin': 3, 'eyes': 'brownlight',
    'hair': 'braids', 'hairColor': 'black', 'beard': 'none',
    'top': 'tee', 'topColor': 'bone', 'glasses': 'none',
  };

  static const choices = <String, Map<Object, String>>{
    'face': {
      0: 'Face 1', 1: 'Face 2', 2: 'Face 3', 3: 'Face 4', //
      4: 'Face 5', 5: 'Face 6', 6: 'Face 7', 7: 'Face 8',
    },
    'skin': {0: 'Fair', 1: 'Light', 2: 'Tan', 3: 'Brown', 4: 'Dark brown', 5: 'Deep brown'},
    'hair': {
      'none': 'Shaved', 'buzz': 'Buzz cut', 'fade': 'Fade', 'short': 'Short', 'swept': 'Swept',
      'messy': 'Messy', 'slick': 'Slicked back', 'afro': 'Afro', 'cornrows': 'Cornrows',
      'braids': 'Braids', 'bob': 'Bob', 'bangs': 'Bangs', 'long': 'Long', 'straight': 'Extra long',
    },
    'hairColor': {
      'black': 'Black', 'brown': 'Brown', 'auburn': 'Auburn', 'blond': 'Blond', //
      'grey': 'Grey', 'red': 'Red', 'blue': 'Blue', 'pink': 'Pink',
    },
    'beard': {
      'none': 'None', 'stubble': 'Stubble', 'mustache': 'Mustache', 'goatee': 'Goatee',
      'short_beard': 'Short beard', 'full_beard': 'Full beard',
    },
    'eyes': {
      'darkbrown': 'Dark brown', 'brownlight': 'Light brown', 'green': 'Green', 'blue': 'Blue', 'grey': 'Grey',
    },
    'glasses': {'none': 'None', 'round': 'Round', 'square': 'Square', 'shades': 'Shades'},
    'top': {'tee': 'T-shirt', 'shirt': 'Open shirt', 'coat': 'Long coat', 'moto': 'High collar jacket'},
    'topColor': {
      'bone': 'White', 'black': 'Black', 'denim': 'Denim', 'red': 'Oxblood', 'green': 'Green', 'brass': 'Mustard',
    },
  };

  static const skinColors = {
    0: Color(0xFFF1C5AC), 1: Color(0xFFDDA57C), 2: Color(0xFFAE7449), //
    3: Color(0xFF8A5636), 4: Color(0xFF5F3822), 5: Color(0xFF3C2317),
  };
  static const eyeColors = {
    'darkbrown': Color(0xFF3B2314), 'brownlight': Color(0xFF9A6A35), 'green': Color(0xFF5E8A55),
    'blue': Color(0xFF5E93C4), 'grey': Color(0xFF9AA5AD),
  };
  static const hairColors = {
    'black': Color(0xFF332C2A), 'brown': Color(0xFF6B4630), 'auburn': Color(0xFF9A4A26),
    'blond': Color(0xFFE3B26C), 'grey': Color(0xFFC4C1BD), 'red': Color(0xFFBF3A2B),
    'blue': Color(0xFF3E7AD0), 'pink': Color(0xFFE866A2),
  };
  static const topColors = {
    'bone': Color(0xFFF7F1E3), 'black': Color(0xFF3A3A42), 'denim': Color(0xFF45679F),
    'red': Color(0xFF8C3530), 'green': Color(0xFF4C7257), 'brass': Color(0xFFD9A03A),
  };

  final Map<String, Object> _picked;

  /// Anything missing or unknown falls back to [start].
  AvatarLook(Map<dynamic, dynamic> saved)
      : _picked = {
          for (final MapEntry(key: part, value: options) in choices.entries)
            part: options.containsKey(saved[part]) ? saved[part] as Object : start[part]!,
        };

  /// The look saved with the coach, or the closest one to a coach designed
  /// before version 1.3.0, which had a cartoon with fewer choices.
  factory AvatarLook.of(Map<String, dynamic> coach) {
    if (coach['look'] case final Map look) return AvatarLook(look);
    if (!coach.containsKey('hairStyle')) return AvatarLook(start);
    final man = coach['beard'] == true || '${coach['voiceId']}'.startsWith('am_');
    return AvatarLook({
      ...start,
      'face': man ? 0 : 4,
      'skin': coach['skin'] ?? 1,
      'hair': const {
        'Short': 'short', 'Long': 'long', 'Curly': 'afro', 'Bun': 'slick', 'Buzz': 'buzz', 'Bald': 'none',
      }[coach['hairStyle']],
      'hairColor': const {
        0: 'black', 1: 'brown', 2: 'auburn', 3: 'blond', 4: 'grey', 5: 'red', 6: 'blue',
      }[coach['hairColor'] ?? 0],
      'beard': coach['beard'] == true ? 'short_beard' : 'none',
      'glasses': coach['glasses'] == true ? 'square' : 'none',
      'topColor': const {
        0: 'green', 1: 'denim', 2: 'red', 3: 'brass', 4: 'denim', 5: 'black',
      }[coach['shirt'] ?? 0],
    });
  }

  /// A whole new person at random.
  factory AvatarLook.surprise(Random random) => AvatarLook({
        for (final MapEntry(key: part, value: options) in choices.entries)
          part: options.keys.elementAt(random.nextInt(options.length)),
      });

  Object operator [](String part) => _picked[part]!;

  AvatarLook change(String part, Object option) => AvatarLook({..._picked, part: option});

  Map<String, dynamic> toJson() => {..._picked};

  /// Bottom to top.
  List<AvatarLayer> get layers {
    AvatarLayer layer(String name, [Color? tint]) =>
        AvatarLayer('assets/avatars/${_picked['face']}/$name.webp', tint);
    final hair = hairColors[_picked['hairColor']]!;
    final dyed = _picked['hairColor'] == 'blue' || _picked['hairColor'] == 'pink';
    return [
      layer('skin${_picked['skin']}'),
      layer('eyes_${_picked['eyes']}'),
      layer('brows', dyed ? hairColors['brown'] : hair),
      if (_picked['beard'] != 'none') layer('beard_${_picked['beard']}', hair),
      layer('top_${_picked['top']}', topColors[_picked['topColor']]),
      if (_picked['hair'] != 'none') layer('hair_${_picked['hair']}', hair),
      if (_picked['glasses'] != 'none') layer('glasses_${_picked['glasses']}'),
    ];
  }
}

/// The coach's face: a realistic 3D person, rendered ahead of time.
class CoachPortrait extends StatelessWidget {
  final Map<String, dynamic> coach;
  final double size;
  const CoachPortrait({super.key, required this.coach, this.size = 96});

  @override
  Widget build(BuildContext context) =>
      AvatarView(look: AvatarLook.of(coach), size: size, label: '${coach['name'] ?? 'Sam'}, your coach');
}

class AvatarView extends StatelessWidget {
  final AvatarLook look;
  final double size;
  final String label;
  const AvatarView({super.key, required this.look, required this.size, required this.label});

  @override
  Widget build(BuildContext context) {
    final pixels = min(512, (size * MediaQuery.devicePixelRatioOf(context)).ceil());
    return Semantics(
      label: label,
      image: true,
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.18),
          gradient: const RadialGradient(
              center: Alignment(0, -0.3), radius: 0.9, colors: [Color(0xFF5B7CC0), Palette.seam, Palette.denim]),
        ),
        child: Stack(fit: StackFit.expand, children: [
          for (final layer in look.layers)
            Image.asset(layer.asset,
                cacheWidth: pixels,
                color: layer.tint,
                colorBlendMode: BlendMode.modulate,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                excludeFromSemantics: true),
        ]),
      ),
    );
  }
}
