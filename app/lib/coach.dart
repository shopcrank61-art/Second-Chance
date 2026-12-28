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
  const CoachContext(this.userName, this.coachName, this.personality, this.soberDays,
      {this.callsYou = '', this.talkStyle = '', this.story = '', this.traits = const []});
  String get address => callsYou.isNotEmpty
      ? callsYou
      : (userName.isEmpty ? 'friend' : userName);
}

const crisisWords = [
  'kill myself', 'suicide', 'end it all', 'hurt myself', 'self harm',
  'want to die', 'no reason to live', 'overdose on purpose',
];

bool isCrisis(String text) {
  final t = text.toLowerCase();
  return crisisWords.any(t.contains);
}

const crisisReply =
    'I am really glad you told me. Please reach out right now: call or text 988 '
    '(Suicide and Crisis Lifeline, free, 24/7), or call 911 if you might act on '
    'these thoughts. You matter, and this moment can pass with help. I will stay '
    'right here with you while you call.';

class LocalCoachBrain implements CoachBrain {
  @override
  Future<String> reply(String input, CoachContext ctx) async {
    final t = input.toLowerCase();
    final name = ctx.address;
    final direct = ctx.personality == 'Direct';
    final funny = ctx.personality == 'Humorous';
    String tone(String gentle, String blunt, String humor) =>
        direct ? blunt : (funny ? humor : gentle);

    if (isCrisis(t)) return crisisReply;
    if (t.contains('crav') || t.contains('want a drink') || t.contains('want to use') ||
        t.contains('urge')) {
      return tone(
        'Okay $name, cravings peak and pass, usually inside 20 minutes. Drink a full glass of water, change rooms or step outside, and let us ride this one out together. What set it off?',
        'Craving noted. Water, move your body, change the scenery. Twenty minutes and it fades. What triggered it?',
        'Ah, the craving goblin. Feed it water, take it for a walk, it gets bored and leaves. What woke it up?');
    }
    if (t.contains('bored')) {
      return 'Boredom is a trigger in disguise. Head to the Boredom ideas in the app, pick something cheap, and turn it into an open invite. Want a walk, food, or people?';
    }
    if (t.contains('sad') || t.contains('depress') || t.contains('lonely') || t.contains('alone')) {
      return tone(
        'I hear you, $name. Lonely days are part of this, they are not the whole story. One small connection helps: a meeting, a call, an open invite for coffee. Want me to help you draft one?',
        'Rough patch. Do not isolate, that is where it gets you. Call one person today. Who is on your list?',
        'The blues are visiting, huh. They do not get to move in. Coffee invite, walk, or a meeting: pick your weapon.');
    }
    if (t.contains('angry') || t.contains('mad') || t.contains('frustrat')) {
      return 'Anger is information, not a command. Walk it off, splash cold water on your face, then tell me what actually happened.';
    }
    if (t.contains('sleep') || t.contains('tired') || t.contains('exhaust')) {
      return 'Rest is recovery work too. Dim the lights, phone down, water by the bed. Tomorrow-you needs tonight-you to sleep.';
    }
    if (t.contains('proud') || t.contains('did it') || t.contains('milestone') || t.contains('days sober')) {
      return 'That is real, $name. ${ctx.soberDays} days did not happen by accident, you did that. Want to post a milestone card to the community?';
    }
    if (t.contains('slip') || t.contains('relaps') || t.contains('drank') || t.contains('used')) {
      return 'Thank you for telling me straight. A slip is an event, not your identity, and your earned days still count in your history. Are you safe right now? Let us talk about what happened and what support looks like today.';
    }
    if (t.contains('exercise') || t.contains('walk') || t.contains('workout')) {
      return 'Yes. Ten minute walk, water before and after. Check the Exercise coach tab and log it, your streak will thank you.';
    }
    if (t.contains('eat') || t.contains('hungry') || t.contains('recipe') || t.contains('food')) {
      return 'Hungry makes everything harder. There are simple cheap recipes in the app. Bean and rice bowl is a solid start, want the steps?';
    }
    if (t.contains('hello') || t.contains('hi') || t.contains('hey')) {
      return 'Hey $name, I am ${ctx.coachName}. Day ${ctx.soberDays} and counting. How are you actually doing today?';
    }
    if (t.contains('who are you') || t.contains('your story') || t.contains('about yourself')) {
      return ctx.story.isEmpty
          ? 'I am ${ctx.coachName}, your peer coach. I am here whenever you need somebody in your corner, $name.'
          : '${ctx.story} That is why I am in your corner, $name.';
    }
    if (t.contains('thank')) return 'Anytime, $name. That is literally what I am here for.';
    final trait = ctx.traits.isEmpty ? '' : ' (${ctx.traits.first.toLowerCase()} as ever)';
    return tone(
      'I am listening, $name$trait. Tell me more about that. And remember, we only have to handle today.',
      'Heard, $name. Keep going, what is the real issue under that?',
      'Okay $name, I am all ears. Spill it, we will sort it out together.');
  }
}
