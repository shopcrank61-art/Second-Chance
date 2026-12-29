import 'safety.dart';

/// The peer sober coach. Ships with a local, rule-based brain so it works
/// free forever with no account and no network. [CoachBrain] is the seam
/// where a free-tier AI API can be plugged in later; never hard-code a key
/// in this repository, load it from user settings or a free-tier proxy.
abstract class CoachBrain {
  Future<String> reply(String input, CoachContext ctx);
}

class CoachContext {
  final String userName, coachName, personality;
  final int soberDays;
  final String callsYou, talkStyle, story;
  final List<String> traits;

  /// What the person asked the coach to remember. Typed by them, optional.
  final String why, triggers, helps;

  /// The person's previous message, and how many they have sent so far.
  final String lastSaid;
  final int turn;

  const CoachContext(this.userName, this.coachName, this.personality, this.soberDays,
      {this.callsYou = '', this.talkStyle = '', this.story = '', this.traits = const [],
      this.why = '', this.triggers = '', this.helps = '', this.lastSaid = '', this.turn = 0});
  String get address => callsYou.isNotEmpty
      ? callsYou
      : (userName.isEmpty ? 'friend' : userName);
}

/// What a message is about. Order matters: the first match wins, so the
/// things that cannot wait come before the everyday ones.
enum _Topic {
  identity(r'\b(are you|is this) (a |an )?(real|human|person|robot|bot|ai|machine)\b|\breal person\b'),
  slip(r'\bi( just| already)?( have|' "'" r've)? ?(just |already )?(drank|relapsed|slipped)\b'
      r'|\bi( just| already)?( have|' "'" r've)? ?(just )?used\b(?! to\b)'
      r'|\bi (had|took) (a|one|some) (drink|beer|shot|hit|bump)s?\b|\bfell off the wagon\b'),
  withdrawal(r'\b(withdrawals?|detox(ing)?|the shakes|shaking|cold turkey)\b'),
  craving(r'\bcrav(e|ing|ings)\b|\burges?\b|\btempted\b|\btriggered\b'
      r'|\b(want|need|wanna) (to )?(a |have a )?(drink|beer|use|get high|smoke)\b'
      r'|\b(almost|about to) (drank|drink|used|use|relapsed?)\b'),
  bored(r'\b(bored|boring|nothing to do)\b'),
  sad(r'\b(sad|depress(ed|ing|ion)|lonely|alone|hopeless|empty|crying|miss (him|her|them))\b'),
  anxious(r'\b(anxious|anxiety|panic(king)?|scared|worried|stressed|overwhelmed)\b'),
  angry(r'\b(angry|mad|furious|pissed|frustrat(ed|ing))\b'),
  shame(r'\b(ashamed|shame|guilty|guilt|hate myself|embarrassed|failure)\b'),
  tired(r'\b(sleep|insomnia|tired|exhausted)\b'),
  proud(r'\b(proud|milestone|days sober|months sober|year sober|i did it|made it through)\b'),
  exercise(r'\b(exercise|walk|workout|gym)\b'),
  food(r'\b(eat|hungry|recipe|food)\b'),
  story(r'\b(who are you|your story|about yourself)\b'),
  thanks(r'\b(thanks|thank you)\b'),
  greeting(r'^\W*(hello|hi|hey|yo|good (morning|evening|afternoon))\b.{0,20}$');

  const _Topic(this.pattern);
  final String pattern;

  static _Topic? of(String text) {
    final t = text.toLowerCase().replaceAll('’', "'");
    for (final topic in values) {
      if (RegExp(topic.pattern).hasMatch(t)) return topic;
    }
    return null;
  }
}

class LocalCoachBrain implements CoachBrain {
  @override
  Future<String> reply(String input, CoachContext ctx) async {
    final danger = safetyKind(input);
    if (danger != null) return safetyReply(danger);

    final name = ctx.address;
    final direct = ctx.personality == 'Direct';
    final funny = ctx.personality == 'Humorous';
    String tone(String gentle, String blunt, String humor) =>
        direct ? blunt : (funny ? humor : gentle);
    String pick(List<String> options) => options[ctx.turn % options.length];

    switch (_Topic.of(input)) {
      case _Topic.identity:
        return 'Straight answer, $name: I am an AI companion, not a real person. I am here any '
            'hour, and I want you to have real people in your corner too. Who is one you could call today?';
      case _Topic.slip:
        return 'Thank you for telling me straight, $name. A slip is an event, not your identity, and '
            'your earned days still count. First thing: are you safe right now? Your tolerance drops '
            'after time away, so what you used to take can hurt you now, and please do not be alone '
            'with it. Who can you call or sit with today?';
      case _Topic.withdrawal:
        return 'I want you to take this seriously, $name. Stopping alcohol or benzos suddenly can be '
            'dangerous, and a doctor can make it safer and easier. Call one today, or the free SAMHSA '
            'helpline, 1-800-662-4357, any hour. Seizures, seeing things, or bad confusion means 911. '
            'How are you feeling right now?';
      case _Topic.craving:
        final because = ctx.why.isEmpty ? '' : ' You told me why you are doing this: ${ctx.why}.';
        final help = ctx.helps.isEmpty
            ? 'Drink a full glass of water and change rooms or step outside'
            : 'You told me what helps: ${ctx.helps}. Do that now';
        return tone(
          'Okay $name, I am with you. Cravings peak and pass.$because $help, and let us ride this one out together. What set it off?',
          'Craving noted. It will pass whether you feed it or not.$because $help. What triggered it?',
          'Ah, the craving goblin. It hates being ignored.$because $help. What woke it up?');
      case _Topic.bored:
        return pick([
          'Boredom is a trigger in disguise. There is a list of cheap ideas under More. Do you want a walk, food, or people?',
          'Restless is a real feeling, $name. Pick something with your hands for ten minutes, one drawer, one meal, one call. Which one?',
        ]);
      case _Topic.sad:
        return tone(
          'I hear you, $name. That is heavy, and I am glad you said it. One small connection helps: a meeting, a call, coffee with somebody. Who feels safe to reach out to?',
          'Rough patch. Do not isolate, that is where it gets you. Call one person today. Who is on your list?',
          'The blues are visiting, huh. They do not get to move in. Coffee, a walk, or a meeting: pick your weapon.');
      case _Topic.anxious:
        return 'Let us slow it down, $name. Breathe in for four, out for six, five times with me. Then '
            'name five things you can see. What is the one worry that is loudest right now?';
      case _Topic.angry:
        return 'Anger is information, not a command. Walk it off, splash cold water on your face, then tell me what actually happened.';
      case _Topic.shame:
        return 'Shame wants you quiet and alone, $name, and you just spoke up. What you did is not who '
            'you are. If a friend told you this same thing, what would you say to them?';
      case _Topic.tired:
        return pick([
          'Rest is recovery work too. Dim the lights, phone down, water by the bed. What is keeping you up?',
          'Being worn out makes everything louder, $name. What is the one thing you can put down until tomorrow?',
        ]);
      case _Topic.proud:
        return ctx.soberDays > 0
            ? 'That is real, $name. ${ctx.soberDays} days did not happen by accident, you did that. What made the difference?'
            : 'That is real, $name, and you did that. What made the difference?';
      case _Topic.exercise:
        return 'Yes. Ten minutes counts, water before and after. Log it under More and watch the streak grow. Are you going now or after we talk?';
      case _Topic.food:
        return 'Hungry makes everything harder. There are simple cheap recipes under More, and a bean and rice bowl is a solid start. What do you have in the kitchen?';
      case _Topic.story:
        return ctx.story.isEmpty
            ? 'I am ${ctx.coachName}, your AI peer coach. I am here whenever you need somebody in your corner, $name.'
            : 'The character you gave me goes like this: ${ctx.story} And I am in your corner, $name.';
      case _Topic.thanks:
        return 'Anytime, $name. That is literally what I am here for.';
      case _Topic.greeting:
        return 'Hey $name, it is ${ctx.coachName}. How are you actually doing today?';
      case null:
        return _open(ctx, tone, pick);
    }
  }

  /// Nothing matched, so stay with what they were already talking about.
  String _open(CoachContext ctx, String Function(String, String, String) tone,
      String Function(List<String>) pick) {
    final name = ctx.address;
    switch (_Topic.of(ctx.lastSaid)) {
      case _Topic.craving:
        return 'Naming it takes some of its power, $name. That is worth knowing for next time. '
            'Is the craving louder or quieter than when we started?';
      case _Topic.slip:
        return 'I am glad you are talking and not hiding, $name. What is one thing that would make the next hour safer?';
      default:
        return pick([
          tone('I am listening, $name. Tell me more about that.',
              'Heard, $name. What is the real issue under that?',
              'Okay $name, I am all ears. Spill it.'),
          tone('That sounds like it matters to you. What was the hardest part?',
              'Okay. What are you going to do about it today?',
              'Plot twist. Then what happened?'),
          tone('Thank you for trusting me with that, $name. How is it sitting with you right now?',
              'Keep going. What do you need right now?',
              'I have my imaginary coffee, keep going. How are you feeling about it?'),
        ]);
    }
  }
}
