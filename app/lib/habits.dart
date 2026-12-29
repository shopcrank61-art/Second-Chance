/// Days in a row a habit was done, counting back from [now]. Today only adds
/// to the streak: a day that is not over yet cannot break it.
int habitStreak(Map habits, String key, DateTime now) {
  bool done(DateTime day) {
    final h = habits[day.toIso8601String().substring(0, 10)] as Map?;
    return key == 'water' ? ((h?['water'] ?? 0) as num) >= 4 : h?[key] == true;
  }

  var day = DateTime(now.year, now.month, now.day);
  var streak = done(day) ? 1 : 0;
  while (done(day = DateTime(day.year, day.month, day.day - 1))) {
    streak++;
  }
  return streak;
}
