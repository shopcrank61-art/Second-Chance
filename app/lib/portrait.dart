import 'dart:math';

import 'package:flutter/material.dart';

/// Someone the coach can be. None of them exist, see assets/people/ABOUT.txt.
class Person {
  final String id;
  final String label;
  final bool woman;
  const Person(this.id, this.label, {required this.woman});

  static const all = [
    Person('woman1', 'Long dark hair, 30s', woman: true),
    Person('woman2', 'Curly hair, 30s', woman: true),
    Person('woman3', 'Blonde, 40s', woman: true),
    Person('woman4', 'Straight black hair, 30s', woman: true),
    Person('woman5', 'Red hair and tattoos, 20s', woman: true),
    Person('man1', 'Short beard, 40s', woman: false),
    Person('man2', 'Wavy hair, 30s', woman: false),
    Person('man3', 'Grey beard, 50s', woman: false),
    Person('man4', 'Black hair and beard, 30s', woman: false),
  ];

  Map<String, String> get outfits => {
        'leather': 'Leather jacket',
        'dressy': woman ? 'Wrap dress' : 'Suit jacket',
        'cozy': 'Sweater',
        'evening': woman ? 'Evening dress' : 'Turtleneck and blazer',
      };
}

/// How the coach looks: a person in an outfit. The pictures ship with the
/// app, so choosing works offline and for free.
class CoachLook {
  final Person person;
  final String outfit;

  /// Anything unknown falls back to the first person and outfit.
  CoachLook(Object? person, Object? outfit)
      : person = Person.all.firstWhere((p) => p.id == person, orElse: () => Person.all.first),
        outfit = Person.all.first.outfits.containsKey(outfit) ? outfit as String : 'leather';

  static const start = {'person': 'woman1', 'outfit': 'leather'};

  /// The look saved with the coach, or the closest person to a coach that was
  /// designed from parts, before version 1.4.0.
  factory CoachLook.of(Map<String, dynamic> coach) {
    final look = coach['look'] is Map ? coach['look'] as Map : coach;
    if (look.containsKey('person')) return CoachLook(look['person'], look['outfit']);
    if (!look.containsKey('skin')) return CoachLook(start['person'], start['outfit']);
    final face = look['face'];
    final man = face is int ? face < 4 : coach['beard'] == true || '${coach['voiceId']}'.startsWith('am_');
    final skin = look['skin'];
    final person = man
        ? const {0: 'man3', 1: 'man3', 2: 'man2', 3: 'man4', 4: 'man1', 5: 'man1'}[skin]
        : const ['red', 'auburn'].contains(look['hairColor'])
            ? 'woman5'
            : const {0: 'woman3', 1: 'woman1', 2: 'woman1', 3: 'woman2', 4: 'woman2', 5: 'woman2'}[skin];
    return CoachLook(person, start['outfit']);
  }

  factory CoachLook.surprise(Random random) => CoachLook(Person.all[random.nextInt(Person.all.length)].id,
      Person.all.first.outfits.keys.elementAt(random.nextInt(Person.all.first.outfits.length)));

  Map<String, dynamic> toJson() => {'person': person.id, 'outfit': outfit};

  String get asset => 'assets/people/${person.id}_$outfit.webp';
}

/// The picture of the coach.
class CoachPortrait extends StatelessWidget {
  final Map<String, dynamic> coach;
  final double size;
  const CoachPortrait({super.key, required this.coach, this.size = 96});

  @override
  Widget build(BuildContext context) =>
      LookView(look: CoachLook.of(coach), size: size, label: '${coach['name'] ?? 'Sam'}, your coach');
}

class LookView extends StatelessWidget {
  final CoachLook look;
  final double size;
  final String label;
  const LookView({super.key, required this.look, required this.size, required this.label});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.18),
        child: Image.asset(look.asset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: min(640, (size * MediaQuery.devicePixelRatioOf(context)).ceil()),
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            semanticLabel: label),
      );
}
