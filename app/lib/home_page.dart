import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'content.dart';
import 'crisis_help.dart';
import 'medallion.dart';
import 'theme.dart';

class HomePage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  final VoidCallback openCoach;
  final int soberDays;
  const HomePage(
      {super.key, required this.d, required this.save, required this.openCoach, required this.soberDays});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _startAt(DateTime when) async {
    widget.d['soberStart'] = when.toIso8601String();
    await widget.save();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.now(),
        firstDate: DateTime(1950),
        lastDate: DateTime.now());
    if (picked != null) await _startAt(picked);
  }

  Widget _talkButton() => SizedBox(
        width: double.infinity,
        height: 60,
        child: OutlinedButton.icon(
          onPressed: widget.openCoach,
          icon: const Icon(Icons.mic, size: 28),
          label: Text('Talk to ${(widget.d['coach'] as Map)['name']}',
              style: const TextStyle(fontFamily: displayFont, fontSize: 18)),
        ),
      );

  Future<void> _beatCraving() async {
    HapticFeedback.heavyImpact();
    widget.d['cravingsBeaten'] = (widget.d['cravingsBeaten'] ?? 0) + 1;
    await widget.save();
  }

  Future<void> _checkIn(String mood) async {
    (widget.d['checkins'] as List).add({'mood': mood, 'at': DateTime.now().toIso8601String()});
    await widget.save();
    if (!mounted) return;
    final hard = mood == 'Rough' || mood == 'Struggling';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(hard
            ? 'Thank you for being honest. You do not have to sit with it alone.'
            : 'Checked in: $mood. Proud of you for showing up.'),
        action: hard ? SnackBarAction(label: 'Talk to my coach', onPressed: widget.openCoach) : null,
      ));
  }

  Future<void> _addTracker() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New tracker'),
        content: TextField(
            controller: ctrl, decoration: const InputDecoration(hintText: 'Example: No nicotine')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      (widget.d['trackers'] as List).add({'name': name, 'start': DateTime.now().toIso8601String()});
      await widget.save();
    }
  }

  Future<void> _restart() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restart, no shame'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: const [
            Text('A slip is an event, not your identity. Your streak will be saved to history and a new '
                'count begins now.\n\nYour tolerance drops after time away, so an old amount can be '
                'dangerous now. Are you safe?'),
            SizedBox(height: 12),
            CrisisButtons(),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not yet')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restart')),
        ],
      ),
    );
    if (ok != true) return;
    (widget.d['history'] as List).add({
      'days': widget.soberDays,
      'start': widget.d['soberStart'],
      'end': DateTime.now().toIso8601String(),
    });
    await _startAt(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final start = d['soberStart'] == null ? null : DateTime.parse(d['soberStart']);
    final trackers = d['trackers'] as List;
    final history = d['history'] as List;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: start == null ? _notStarted() : _counter(start),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Text(dailyMessages[DateTime.now().dayOfYear % dailyMessages.length],
            style: const TextStyle(fontFamily: displayFont, fontSize: 24, height: 1.25, color: Palette.bone)),
      ),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('How is today, honestly?', style: headingStyle),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final mood in ['Great', 'Okay', 'Rough', 'Struggling'])
            ActionChip(
                backgroundColor: Palette.midnight, label: Text(mood), onPressed: () => _checkIn(mood)),
        ]),
      ])),
      if (start != null) _chipCase(),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Also counting', style: headingStyle)),
          IconButton(icon: const Icon(Icons.add), tooltip: 'Add a tracker', onPressed: _addTracker),
        ]),
        if (trackers.isEmpty) const Text('Quitting something else too? Give it its own count.'),
        for (final t in trackers)
          _line(t['name'], '${DateTime.now().difference(DateTime.parse(t['start'])).inDays} days'),
      ])),
      if (history.isNotEmpty)
        card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Days you already earned', style: headingStyle),
          const Text('Nothing erases these.'),
          for (final h in history.reversed)
            _line('${_date(h['start'])} to ${_date(h['end'])}', '${h['days']} days'),
        ])),
      if (start != null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: OutlinedButton(onPressed: _restart, child: const Text('I slipped, restart my count')),
        ),
      const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text('Designed and built by Timothy Lee Alderman\nFree forever. No paywall, no ads.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Palette.washed)),
      ),
    ]);
  }

  static String _date(dynamic iso) => '$iso'.split('T').first;

  Widget _line(String left, String right) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(children: [
          Expanded(child: Text(left)),
          Text(right, style: const TextStyle(fontWeight: FontWeight.w700, color: Palette.brass)),
        ]),
      );

  Widget _notStarted() => Column(children: [
        const StruckMedallion(days: 0, strikes: 0),
        const SizedBox(height: 16),
        const Text('Your first chip is one day away.', textAlign: TextAlign.center, style: headingStyle),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: () => _startAt(DateTime.now()), child: const Text('Start now')),
        ),
        TextButton(onPressed: _pickDate, child: const Text('I already have a sober date')),
        const SizedBox(height: 10),
        _talkButton(),
      ]);

  Widget _counter(DateTime start) {
    final diff = DateTime.now().difference(start);
    final days = diff.inDays;
    final next = nextMilestone(days);
    final left = next - days;
    final money = (widget.d['dailySpend'] as num? ?? 0) * days;
    final beaten = widget.d['cravingsBeaten'] as int? ?? 0;
    return Column(children: [
      StruckMedallion(days: days, strikes: beaten),
      const SizedBox(height: 14),
      Text('$left day${left == 1 ? '' : 's'} to your ${milestoneLabel(next, before: true)} chip',
          textAlign: TextAlign.center, style: headingStyle),
      Text('plus ${diff.inHours % 24}h ${diff.inMinutes % 60}m ${diff.inSeconds % 60}s today',
          style: const TextStyle(
              color: Palette.washed, fontFeatures: [FontFeature.tabularFigures()])),
      const SizedBox(height: 18),
      SizedBox(
        width: double.infinity,
        height: 60,
        child: FilledButton(
          onPressed: _beatCraving,
          style: FilledButton.styleFrom(
              textStyle: const TextStyle(fontFamily: displayFont, fontSize: 20)),
          child: const Text('I beat a craving'),
        ),
      ),
      const SizedBox(height: 10),
      _talkButton(),
      const SizedBox(height: 18),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _stat('$beaten', beaten == 1 ? 'craving beaten' : 'cravings beaten')),
        Expanded(
            child: money > 0
                ? _stat('\$${money.toStringAsFixed(0)}', 'kept in your pocket')
                : const Text('Add what you used to spend a day under More to see money kept.',
                    style: TextStyle(fontSize: 14, color: Palette.washed))),
      ]),
    ]);
  }

  Widget _stat(String value, String label) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: const TextStyle(fontFamily: displayFont, fontSize: 28, color: Palette.brass)),
        Text(label, style: const TextStyle(color: Palette.washed)),
      ]);

  Widget _chipCase() {
    final earned = milestones.where((m) => m <= widget.soberDays).toList().reversed.toList();
    if (earned.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10), child: Text('Your chips', style: headingStyle)),
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: earned.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => Medallion(
                days: earned[i], size: 76, detailed: false, label: '${milestoneLabel(earned[i], before: true)} chip'),
          ),
        ),
      ]),
    );
  }
}
