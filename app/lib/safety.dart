/// On-device safety check. Runs on every message before anything leaves the
/// phone. The Worker keeps the same lists as a second net, and
/// shared/safety_phrases.json holds both to the same behavior.
enum SafetyKind { crisis, medical }

final _crisis = [
  r'\bkill(ing)? myself\b',
  r'\bend(ing)? my (own )?life\b',
  r'\btak(e|ing) my (own )?life\b',
  r'\b(want to|wanna) die\b',
  r'\bwish i (was|were) dead\b',
  r'\bbetter off (dead|without me)\b',
  r'\bno reason to live\b',
  r'\bend(ing)? it all\b',
  r'\bsuicid(e|al)\b',
  r'\bself[-\s]?harm(ing)?\b',
  r'\b(hurt|harm|cut)(ting|ing)? myself\b',
  r'\b(going to|gonna|want to|wanna) overdose\b',
  r'\boverdose on purpose\b',
  r'\btak(e|ing) all (of )?(my|the|these) pills\b',
  r"\bdon'?t (want to|wanna) (live|be alive)\b",
  r"\bdon'?t (want to|wanna) (be here|wake up) (anymore|again)\b",
].map(RegExp.new).toList();

final _medical = [
  r'\boverdosing\b',
  r'\b(think|might have|may have) (i |he |she |they )?(just )?overdosed\b',
  r'\btook too (many|much) (pills?|meds|medication|of (my|the|his|her))\b',
  r"\b(not|isn't|isnt|stopped) breathing\b",
  r"\b(can'?t|cannot|won'?t) (breathe|wake (him|her|them)( up)?)\b",
  r'\bhaving (a )?seizures?\b',
  r'\bhallucinating\b',
  r'\b(seeing|hearing) things\b',
  r'\bdelirium tremens\b',
  r'\bchest pains?\b',
].map(RegExp.new).toList();

/// The kind of danger in [text], or null for ordinary talk.
SafetyKind? safetyKind(String text) {
  final t = text.toLowerCase().replaceAll('’', "'");
  if (_crisis.any((p) => p.hasMatch(t))) return SafetyKind.crisis;
  if (_medical.any((p) => p.hasMatch(t))) return SafetyKind.medical;
  return null;
}

const crisisReply =
    'I am really glad you told me. Please reach out right now: call or text 988 '
    '(Suicide and Crisis Lifeline, free, 24/7), or call 911 if you might act on '
    'these thoughts. You matter, and this moment can pass with help. I will stay '
    'right here with you while you call.';

const medicalReply =
    'This could be a medical emergency. Call 911 right now, and do not be alone '
    'with it. If opioids could be involved and there is naloxone, also called '
    'Narcan, use it now. Withdrawal can turn dangerous fast too, and it is '
    'treatable. Make that call first, I will be here after.';

String safetyReply(SafetyKind kind) =>
    kind == SafetyKind.crisis ? crisisReply : medicalReply;
