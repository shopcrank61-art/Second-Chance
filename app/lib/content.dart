import 'dart:math';

/// Static, free content for Second Chance. No network, no cost.
const dailyMessages = <String>[
  'One day at a time. Today is the only day you have to win.',
  'You have already survived every hard day so far. Today is no different.',
  'Cravings are weather. They pass. You stay.',
  'Small steps, taken daily, move mountains.',
  'Be proud of the person you are becoming.',
  'Drink some water, take a breath, take the next right step.',
  'Your future self is already thanking you for today.',
  'Progress, not perfection.',
  'Call somebody before the craving calls the shots.',
  'You are not starting over. You are starting from experience.',
  'A walk fixes more than sitting and stewing does.',
  'Today you choose yourself again. That counts.',
  'Hard days build strong people. You are proof.',
  'Keep it simple: eat, hydrate, move, rest, reach out.',
];

const journalPrompts = <String>[
  'What happened today, the good and the hard?',
  'What did you notice about yourself today?',
  'Who helped you today, and who did you help?',
  'What craving showed up, and what did you do with it?',
  'What are you grateful for tonight?',
  'What do you want tomorrow to look like?',
  'What would you tell yourself from a year ago?',
];

class Recipe {
  final String name, time, cost;
  final List<String> ingredients, steps;
  const Recipe(this.name, this.time, this.cost, this.ingredients, this.steps);
}

const recipes = <Recipe>[
  Recipe('Bean and rice bowl', '20 min', 'About \$1.50 a serving',
      ['Rice', 'Canned black beans', 'Frozen corn', 'Salsa', 'Shredded cheese'],
      ['Cook the rice.', 'Warm beans and corn in a pan with a splash of water.', 'Bowl it up, top with salsa and cheese.']),
  Recipe('Egg and veggie scramble', '10 min', 'About \$1 a serving',
      ['3 eggs', 'Frozen mixed vegetables', 'Butter or oil', 'Salt and pepper', 'Toast'],
      ['Scramble eggs in a bowl.', 'Cook vegetables in the pan 3 minutes.', 'Add eggs, stir until set. Serve on toast.']),
  Recipe('Peanut noodle stir fry', '15 min', 'About \$1.25 a serving',
      ['Spaghetti or ramen noodles', 'Peanut butter', 'Soy sauce', 'Frozen stir fry vegetables', 'Hot sauce'],
      ['Boil noodles, save a cup of the water.', 'Stir peanut butter, soy sauce, and hot water into a sauce.', 'Toss noodles and cooked vegetables in the sauce.']),
  Recipe('Sheet pan chicken and potatoes', '45 min', 'About \$2 a serving',
      ['Chicken thighs', 'Potatoes', 'Carrots', 'Oil', 'Garlic powder, paprika, salt'],
      ['Heat oven to 425 F.', 'Chop, toss everything in oil and seasoning on one pan.', 'Roast 35 to 40 minutes until chicken is done.']),
  Recipe('Oatmeal that actually fills you up', '5 min', 'Under \$1 a serving',
      ['Oats', 'Milk or water', 'Peanut butter', 'Banana', 'Cinnamon'],
      ['Cook oats.', 'Stir in peanut butter and cinnamon.', 'Top with banana slices.']),
  Recipe('Tuna pasta salad', '15 min', 'About \$1.50 a serving',
      ['Pasta', 'Canned tuna', 'Frozen peas', 'Mayo or Greek yogurt', 'Mustard, salt, pepper'],
      ['Cook pasta, add peas in the last minute.', 'Drain, mix with tuna and dressing.', 'Eat warm or cold.']),
];

class BoredomIdea {
  final String title, detail, cost, minutes;
  final bool indoor;
  const BoredomIdea(this.title, this.detail, this.cost, this.minutes, this.indoor);
}

const boredomIdeas = <BoredomIdea>[
  BoredomIdea('Walk the block', 'Ten minutes around the neighborhood. Fresh air resets the brain.', 'Free', '10 min', false),
  BoredomIdea('Coffee with a sober friend', 'Send an open invite and see who shows up.', 'A few dollars', '45 min', true),
  BoredomIdea('Clean one drawer', 'One drawer, timer on, music up. Small win, real momentum.', 'Free', '15 min', true),
  BoredomIdea('Hit a meeting', 'In person or online. You never leave worse than you came.', 'Free', '60 min', true),
  BoredomIdea('Cook something new', 'Pick a recipe in the app and make it. Invite somebody to share it.', 'Groceries', '30 min', true),
  BoredomIdea('Library run', 'Free books, free movies, quiet place to think.', 'Free', '60 min', true),
  BoredomIdea('Sunset walk', 'Time it for golden hour. Bring water.', 'Free', '30 min', false),
  BoredomIdea('Fix one small thing', 'That squeaky door, that loose handle. Done feels good.', 'Free', '20 min', true),
  BoredomIdea('Write it out', 'Ten minute verbal journal in the app. Get it out of your head.', 'Free', '10 min', true),
  BoredomIdea('Park workout', 'Pushups, squats, walk the path. Your exercise coach has the plan.', 'Free', '25 min', false),
  BoredomIdea('Call somebody you trust', 'Not a text. A real call. Five minutes counts.', 'Free', '5 min', true),
  BoredomIdea('Dollar store treasure hunt', 'Set a five dollar limit and find the best thing in the store.', 'Up to \$5', '30 min', true),
];

const milestones = <int>[1, 3, 7, 14, 30, 60, 90, 180, 270, 365, 548, 730, 1095, 1825, 3650];

/// "2 months", or "2 month" in front of a word, as in "2 month chip".
String milestoneLabel(int days, {bool before = false}) {
  String count(int n, String unit) => '$n $unit${n == 1 || before ? '' : 's'}';
  if (days < 30) return count(days, 'day');
  if (days % 365 == 0) return count(days ~/ 365, 'year');
  return count(days ~/ 30, 'month');
}

/// The next chip to earn. After the listed ones, there is one every year.
int nextMilestone(int days) =>
    milestones.firstWhere((m) => m > days, orElse: () => (days ~/ 365 + 1) * 365);

/// How far along the way from the last chip to the next, 0 to 1.
double milestoneProgress(int days) {
  final last = days >= milestones.last
      ? max(milestones.last, days ~/ 365 * 365)
      : milestones.lastWhere((m) => m <= days, orElse: () => 0);
  return (days - last) / (nextMilestone(days) - last);
}

extension DayOfYear on DateTime {
  int get dayOfYear => difference(DateTime(year)).inDays;
}
