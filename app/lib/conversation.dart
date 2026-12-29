import 'coach.dart';
import 'safety.dart';

/// Where a reply came from, so the screen can be honest about it.
enum ReplySource { safety, cloud, phone }

class ReplyPart {
  final String text;
  final ReplySource source;
  const ReplyPart(this.text, this.source);
}

/// One coach turn: the safety check first, then the online coach ([cloud],
/// null in offline mode), then the coach on the phone if nothing came back.
Stream<ReplyPart> coachReply({
  required String text,
  required CoachContext ctx,
  required Stream<String> Function(String text)? cloud,
}) async* {
  final danger = safetyKind(text);
  if (danger != null) {
    yield ReplyPart(safetyReply(danger), ReplySource.safety);
    return;
  }
  var answered = false;
  if (cloud != null) {
    await for (final token in cloud(text)) {
      answered = answered || token.trim().isNotEmpty;
      yield ReplyPart(token, ReplySource.cloud);
    }
  }
  if (!answered) {
    yield ReplyPart(await LocalCoachBrain().reply(text, ctx), ReplySource.phone);
  }
}
