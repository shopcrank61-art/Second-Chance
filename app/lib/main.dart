import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'coach.dart';
import 'portrait.dart';
import 'content.dart';
import 'store.dart';
import 'voice_engine.dart';
import 'voice_ladder.dart';
import 'kokoro_voice.dart';
import 'barge_in.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  runApp(const SecondChanceApp());
}

class SecondChanceApp extends StatelessWidget {
  const SecondChanceApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Second Chance',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF0E7C66), brightness: Brightness.dark),
      ),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  Map<String, dynamic> d = {...defaults(), ...Store.data};
  Future<void> save() async {
    await Store.save(d);
    if (mounted) setState(() {});
  }

  DateTime? get soberStart =>
      d['soberStart'] == null ? null : DateTime.parse(d['soberStart']);
  int get soberDays =>
      soberStart == null ? 0 : DateTime.now().difference(soberStart!).inDays;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(d: d, save: save, soberDays: soberDays),
      CoachPage(d: d, save: save, soberDays: soberDays),
      JournalPage(d: d, save: save),
      CommunityPage(d: d, save: save, soberDays: soberDays),
      MorePage(d: d, save: save),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Second Chance', style: TextStyle(fontWeight: FontWeight.bold)),
          Text('One day at a time. Together.', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          IconButton(
            icon: const Icon(Icons.emergency),
            tooltip: 'Crisis help: call or text 988',
            onPressed: () => showDialog(
              context: context,
              builder: (_) => AlertDialog(
                title: const Text('You are not alone'),
                content: const Text(
                    'Call or text 988, the Suicide and Crisis Lifeline. Free, confidential, 24/7. '
                    'If you might act on urges to hurt yourself, call 911.\n\n'
                    'Second Chance is a peer companion, not a therapist, sponsor, or medical professional.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                ],
              ),
            ),
          ),
        ],
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.timer), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.forum), label: 'Coach'),
          NavigationDestination(icon: Icon(Icons.mic), label: 'Journal'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Community'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}

Widget card(BuildContext c, Widget child) => Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );

class HomePage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  final int soberDays;
  const HomePage({super.key, required this.d, required this.save, required this.soberDays});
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

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final start = d['soberStart'] == null ? null : DateTime.parse(d['soberStart']);
    final msg = dailyMessages[DateTime.now().dayOfYear % dailyMessages.length];
    return ListView(children: [
      card(context, Column(children: [
        const Text('Sober time', style: TextStyle(fontSize: 16)),
        if (start == null) ...[
          const SizedBox(height: 8),
          const Text('Set your sober start to begin the count-up.'),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () async {
              d['soberStart'] = DateTime.now().toIso8601String();
              await widget.save();
            },
            child: const Text('Start now'),
          ),
          TextButton(
            onPressed: () async {
              final picked = await showDatePicker(
                  context: context,
                  initialDate: DateTime.now(),
                  firstDate: DateTime(1950),
                  lastDate: DateTime.now());
              if (picked != null) {
                d['soberStart'] = picked.toIso8601String();
                await widget.save();
              }
            },
            child: const Text('Pick my sober date'),
          ),
        ] else
          Builder(builder: (_) {
            final diff = DateTime.now().difference(start);
            final days = diff.inDays;
            final next = milestones.firstWhere((m) => m > days, orElse: () => days);
            final money = (d['dailySpend'] as num? ?? 0) * days;
            return Column(children: [
              Text('$days', style: const TextStyle(fontSize: 64, fontWeight: FontWeight.bold)),
              const Text('days sober'),
              Text('${diff.inHours % 24}h ${diff.inMinutes % 60}m ${diff.inSeconds % 60}s'),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: next == 0 ? 1 : (days / next).clamp(0, 1)),
              Text('Next milestone: ${milestoneLabel(next)}'),
              const SizedBox(height: 8),
              Wrap(spacing: 16, children: [
                Chip(label: Text('Money kept: \$${money.toStringAsFixed(0)}')),
                Chip(label: Text('Cravings beaten: ${d['cravingsBeaten'] ?? 0}')),
              ]),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  d['cravingsBeaten'] = (d['cravingsBeaten'] ?? 0) + 1;
                  await widget.save();
                },
                child: const Text('I beat a craving'),
              ),
            ]);
          }),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Today\'s message', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(msg, style: const TextStyle(fontSize: 17)),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Daily check-in', style: TextStyle(fontWeight: FontWeight.bold)),
        const Text('How is today, honestly?'),
        Wrap(spacing: 8, children: [
          for (final mood in ['Great', 'Okay', 'Rough', 'Struggling'])
            ActionChip(
              label: Text(mood),
              onPressed: () async {
                (d['checkins'] as List).add(
                    {'mood': mood, 'at': DateTime.now().toIso8601String()});
                await widget.save();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Checked in: $mood. Proud of you for showing up.')));
                }
              },
            ),
        ]),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Trackers', style: TextStyle(fontWeight: FontWeight.bold)),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () async {
              final ctrl = TextEditingController();
              final name = await showDialog<String>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('New tracker'),
                  content: TextField(controller: ctrl, decoration: const InputDecoration(
                      hintText: 'Example: No nicotine')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, ctrl.text.trim()),
                        child: const Text('Add')),
                  ],
                ),
              );
              if (name != null && name.isNotEmpty) {
                (d['trackers'] as List).add(
                    {'name': name, 'start': DateTime.now().toIso8601String()});
                await widget.save();
              }
            },
          ),
        ]),
        if ((d['trackers'] as List).isEmpty) const Text('Add trackers beside your main countdown.'),
        for (final t in (d['trackers'] as List))
          ListTile(
            title: Text(t['name']),
            subtitle: Text(
                '${DateTime.now().difference(DateTime.parse(t['start'])).inDays} days'),
          ),
      ])),
      if ((d['history'] as List).isNotEmpty)
        card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Streak history', style: TextStyle(fontWeight: FontWeight.bold)),
          const Text('Earned days are never erased.'),
          for (final h in (d['history'] as List).reversed)
            ListTile(title: Text('${h['days']} days'), subtitle: Text('${h['start']} to ${h['end']}')),
        ])),
      Padding(
        padding: const EdgeInsets.all(16),
        child: OutlinedButton(
          onPressed: start == null
              ? null
              : () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('Restart, no shame'),
                      content: const Text(
                          'A slip is an event, not your identity. Your streak will be saved to history and a new count begins now. Are you safe? If not, call or text 988.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not yet')),
                        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restart')),
                      ],
                    ),
                  );
                  if (ok == true) {
                    (d['history'] as List).add({
                      'days': widget.soberDays,
                      'start': d['soberStart'],
                      'end': DateTime.now().toIso8601String(),
                    });
                    d['soberStart'] = DateTime.now().toIso8601String();
                    await widget.save();
                  }
                },
          child: const Text('I slipped, restart my count'),
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(bottom: 24),
        child: Center(child: Text('Designed and built by Timothy Lee Alderman\nFree forever. No paywall, no ads.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
      ),
    ]);
  }
}

extension on DateTime {
  int get dayOfYear => difference(DateTime(year)).inDays;
}

class CoachPage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  final int soberDays;
  const CoachPage({super.key, required this.d, required this.save, required this.soberDays});
  @override
  State<CoachPage> createState() => _CoachPageState();
}

class _CoachPageState extends State<CoachPage> {
  final brain = LocalCoachBrain();
  final voice = CompanionVoice();
  bool _interrupt = false;
  final stt = SpeechToText();
  final input = TextEditingController();
  final msgs = <Map<String, String>>[];
  bool conversationOn = false;
  bool listening = false;
  bool speaking = false;
  String status = 'Tap Talk and just talk. I will listen, answer out loud, and keep listening until you stop.';
  bool? naturalDownloaded;
  double? downloadProgress;
  bool _promptShown = false;
  final bargeIn = BargeInListener();
  static const _fillers = [
    'Yeah, I hear you.',
    'Hmm, give me a sec.',
    'Okay, let me think on that.',
  ];
  int _fillerIx = 0;

  Map<String, dynamic> get coach => (widget.d['coach'] as Map).cast<String, dynamic>();

  @override
  void initState() {
    super.initState();
    voice.init(coach);
    _checkNaturalVoice(autoPromptOnWifi: true);
  }

  Future<void> _checkNaturalVoice({bool autoPromptOnWifi = false}) async {
    await voice.refreshKokoroState();
    if (!mounted) return;
    setState(() => naturalDownloaded = voice.kokoroDownloaded);
    if (autoPromptOnWifi &&
        naturalDownloaded == false &&
        widget.d['voicePromptDismissed'] != true &&
        await KokoroVoice.isOnWifi()) {
      _promptNaturalVoice();
    }
  }

  Future<void> _downloadNaturalVoice() async {
    setState(() => downloadProgress = 0);
    final ok = await voice.kokoro.download(onProgress: (v) {
      if (mounted) setState(() => downloadProgress = v);
    });
    if (!mounted) return;
    setState(() {
      downloadProgress = null;
      naturalDownloaded = ok;
      status = ok
          ? 'Natural voice ready. Tap Talk, your coach sounds like a person now.'
          : (voice.kokoro.lastError ?? 'Download did not finish. Try again on Wi-Fi.');
    });
    await voice.refreshKokoroState();
  }

  /// Prominent first-Talk prompt: robot voice is a choice, never a surprise.
  Future<bool> _promptNaturalVoice() async {
    if (_promptShown || !mounted) return true;
    _promptShown = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Get the natural voice first?'),
        content: const Text(
            'Your coach is using the robot device voice because the natural '
            'voice is not downloaded yet. One download, about 132 MB, Wi-Fi '
            'recommended. After that it is free and offline forever.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'later'),
              child: const Text('Talk with robot voice for now')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'download'),
              child: const Text('Download natural voice')),
        ],
      ),
    );
    if (choice == 'download') {
      await _downloadNaturalVoice();
      return naturalDownloaded == true;
    }
    widget.d['voicePromptDismissed'] = true;
    await widget.save();
    return true;
  }

  @override
  void dispose() {
    conversationOn = false;
    stt.stop();
    voice.stop();
    super.dispose();
  }

  CoachContext get _ctx => CoachContext(
        widget.d['name'] ?? '',
        coach['name'] ?? 'Sam',
        coach['personality'] ?? 'Gentle',
        widget.soberDays,
        callsYou: coach['callsYou'] ?? '',
        talkStyle: coach['talkStyle'] ?? '',
        story: coach['story'] ?? '',
        traits: ((coach['traits'] as List?) ?? []).map((e) => '$e').toList(),
      );

  Future<void> send(String text, {bool fromVoice = false}) async {
    if (text.trim().isEmpty) return;
    _interrupt = false;
    setState(() => msgs.add({'who': 'me', 'text': text.trim()}));
    input.clear();
    final wantSpeak = coach['speak'] == true || fromVoice;
    final offlineOnly = coach['offlineOnly'] == true;
    var reply = '';
    // Rung 1: cloud brain streamed sentence by sentence. Crisis stays local.
    if (!offlineOnly && !isCrisis(text)) {
      final persona = PersonaPacket(_ctx,
          msgs.map((m) => {'who': m['who']!, 'text': m['text']!}).toList());
      final chunker = SentenceChunker();
      final spoken = <Future<void>>[];
      var firstAudioQueued = false;
      // Filler if first audio is not ready in ~700ms. Never on crisis
      // (crisis never reaches the cloud path). Serial queue keeps order.
      final fillerTimer = wantSpeak
          ? Timer(const Duration(milliseconds: 700), () {
              if (!firstAudioQueued && !_interrupt && mounted) {
                spoken.add(voice.speak(_fillers[_fillerIx++ % _fillers.length]));
              }
            })
          : null;
      if (wantSpeak && conversationOn) {
        bargeIn.start(onBargeIn: () { if (speaking) interrupt(); });
      }
      if (wantSpeak && mounted) {
        setState(() { speaking = true; status = '${coach['name']} is talking... tap Interrupt to cut in.'; });
      }
      await for (final token in cloudCoachSentences(
          input: text, persona: persona, install: installId(widget.d))) {
        if (_interrupt) break;
        reply += token;
        if (wantSpeak) {
          for (final sentence in chunker.add(token)) {
            firstAudioQueued = true;
            spoken.add(voice.speak(sentence));
          }
        }
      }
      final tail = chunker.flush();
      if (wantSpeak && tail != null && !_interrupt) spoken.add(voice.speak(tail));
      fillerTimer?.cancel();
      if (spoken.isNotEmpty) await Future.wait(spoken);
      await bargeIn.stop();
      if (mounted) setState(() => speaking = false);
    }
    // Rung 3 floor: local coach, same voice, invisible step-down.
    if (reply.trim().isEmpty) {
      reply = await brain.reply(text, _ctx);
      if (wantSpeak && !_interrupt) {
        if (mounted) setState(() { speaking = true; status = '${coach['name']} is talking... tap Interrupt to cut in.'; });
        await voice.applyChoice(coach);
        await voice.speak(reply);
        if (mounted) setState(() => speaking = false);
      }
    }
    if (!mounted) return;
    setState(() => msgs.add({'who': 'coach', 'text': reply.trim()}));
    await widget.save();
  }

  Future<void> interrupt() async {
    _interrupt = true;
    await bargeIn.stop();
    await voice.stop();
    if (mounted) setState(() { speaking = false; status = 'Okay, I am listening.'; });
    if (conversationOn) _listenOnce();
  }

  /// Talk button: triggers the Android microphone permission request through
  /// speech_to_text, then holds a real conversation loop: listen, transcribe,
  /// coach answers out loud, listen again, until Stop.
  Future<void> toggleConversation() async {
    if (conversationOn) {
      setState(() {
        conversationOn = false;
        listening = false;
        status = 'Conversation stopped. Tap Talk anytime.';
      });
      await stt.stop();
      await voice.stop();
      return;
    }
    final available = await stt.initialize(
      onError: (e) {
        if (mounted && conversationOn) {
          setState(() => status = 'Microphone hiccup (${e.errorMsg}). Tap Talk to try again, or type below.');
        }
      },
      onStatus: (s) {
        if (mounted && s == 'notListening' && conversationOn && !speaking && !listening) {
          _listenOnce();
        }
      },
    );
    if (!available) {
      if (mounted) {
        setState(() => status =
            'Microphone permission was not granted, or voice recognition is unavailable. '
            'Allow microphone access for Second Chance in Android Settings, then tap Talk. Typing below always works.');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Microphone permission needed for voice conversation. Typing works too.')));
      }
      return;
    }
    await _checkNaturalVoice();
    if (naturalDownloaded == false &&
        widget.d['voicePromptDismissed'] != true) {
      final proceed = await _promptNaturalVoice();
      if (!proceed || !mounted) return;
    }
    setState(() => conversationOn = true);
    await _listenOnce();
  }

  Future<void> _listenOnce() async {
    if (!conversationOn || !mounted || listening) return;
    setState(() {
      listening = true;
      status = 'Listening... talk to ${coach['name']}.';
    });
    await stt.listen(
      listenOptions: SpeechListenOptions(
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(milliseconds: 1200),
        partialResults: true,
      ),
      onResult: (r) async {
        input.text = r.recognizedWords;
        if (!r.finalResult) return;
        setState(() => listening = false);
        if (r.recognizedWords.trim().isEmpty) {
          if (conversationOn) _listenOnce();
          return;
        }
        await send(r.recognizedWords, fromVoice: true);
        if (conversationOn && mounted) {
          setState(() => status = 'Your turn. I am listening.');
          await _listenOnce();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      card(context, Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CoachPortrait(coach: coach, size: 88),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(coach['name'] ?? 'Sam',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          Text(
            [
              if ((coach['traits'] as List?)?.isNotEmpty ?? false)
                (coach['traits'] as List).join(' · '),
              coach['talkStyle'] ?? '',
            ].where((e) => '$e'.isNotEmpty).join('\n'),
            style: const TextStyle(fontSize: 12),
          ),
          const Text('Peer sober coach. Not a therapist or sponsor. Crisis: 988.',
              style: TextStyle(fontSize: 12)),
        ])),
        IconButton(
          icon: const Icon(Icons.tune),
          tooltip: 'Design your coach',
          onPressed: () async {
            await Navigator.push(context,
                MaterialPageRoute(builder: (_) => CoachSettings(d: widget.d, save: widget.save)));
            if (mounted) setState(() {});
          },
        ),
      ])),
      Expanded(
        child: msgs.isEmpty
            ? Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CoachPortrait(coach: coach, size: 140),
                  const SizedBox(height: 14),
                  Text(
                      'Hey${(coach['callsYou'] ?? '').toString().isEmpty ? '' : ' ${coach['callsYou']}'}, I am ${coach['name']}. Tap Talk and talk to me like a person. I will answer out loud and keep listening.',
                      textAlign: TextAlign.center),
                ])))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: msgs.length,
                itemBuilder: (_, i) {
                  final m = msgs[i];
                  final mine = m['who'] == 'me';
                  return Row(
                    mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!mine) ...[
                        CoachPortrait(coach: coach, size: 36),
                        const SizedBox(width: 8),
                      ],
                      Flexible(child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(12),
                        constraints: const BoxConstraints(maxWidth: 300),
                        decoration: BoxDecoration(
                          color: mine
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(m['text']!),
                      )),
                    ],
                  );
                },
              ),
      ),
      if (naturalDownloaded == false)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Natural voice not downloaded yet',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(downloadProgress != null
                    ? 'Downloading natural voice... ${(downloadProgress! * 100).round()}%'
                    : 'Right now your coach sounds like a robot. Download the '
                        'natural voice once (about 132 MB, Wi-Fi recommended), '
                        'then it is free and offline forever.'),
                if (downloadProgress != null)
                  LinearProgressIndicator(value: downloadProgress),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: downloadProgress != null ? null : _downloadNaturalVoice,
                  icon: const Icon(Icons.download),
                  label: const Text('Download natural voice'),
                ),
              ]),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
            naturalDownloaded == null
                ? status
                : '$status\n${voice.statusLine}',
            style: const TextStyle(fontSize: 12),
            textAlign: TextAlign.center),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          FilledButton.icon(
            onPressed: toggleConversation,
            icon: Icon(conversationOn ? Icons.stop : Icons.mic),
            label: Text(conversationOn ? 'Stop' : 'Talk'),
          ),
          if (speaking) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: interrupt,
              icon: const Icon(Icons.front_hand),
              label: const Text('Interrupt'),
            ),
          ],
          const SizedBox(width: 8),
          Expanded(child: TextField(
            controller: input,
            decoration: InputDecoration(
                hintText: listening ? 'Listening...' : 'Or type to ${coach['name']}...',
                border: const OutlineInputBorder()),
            onSubmitted: (v) => send(v),
          )),
          IconButton(onPressed: () => send(input.text), icon: const Icon(Icons.send)),
        ]),
      ),
    ]);
  }
}

class CoachSettings extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  const CoachSettings({super.key, required this.d, required this.save});
  @override
  State<CoachSettings> createState() => _CoachSettingsState();
}

class _CoachSettingsState extends State<CoachSettings> {
  static const traitOptions = [
    'Warm', 'Steady', 'Funny', 'Blunt', 'Patient', 'Tough love',
    'Faith-friendly', 'No-nonsense', 'Encouraging', 'Calm'
  ];

  @override
  Widget build(BuildContext context) {
    final coach = (widget.d['coach'] as Map).cast<String, dynamic>();
    final traits = ((coach['traits'] as List?) ?? []).map((e) => '$e').toList();
    Future<void> set(String k, dynamic v) async {
      coach[k] = v;
      await widget.save();
      if (mounted) setState(() {});
    }

    Widget swatches(String label, List<int> colors, String key) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            Wrap(spacing: 8, children: [
              for (var i = 0; i < colors.length; i++)
                GestureDetector(
                  onTap: () => set(key, i),
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: Color(colors[i]),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: coach[key] == i ? Colors.white : Colors.transparent, width: 3),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 12),
          ],
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Design your coach')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(child: CoachPortrait(coach: coach, size: 180)),
        const SizedBox(height: 8),
        const Center(child: Text('Design a person you feel comfortable talking to. Change anything, anytime.')),
        const SizedBox(height: 16),
        TextFormField(
          initialValue: coach['name'],
          decoration: const InputDecoration(labelText: 'Their name', border: OutlineInputBorder()),
          onChanged: (v) => set('name', v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: coach['callsYou'],
          decoration: const InputDecoration(
              labelText: 'What they call you', hintText: 'Your name, or a nickname',
              border: OutlineInputBorder()),
          onChanged: (v) => set('callsYou', v),
        ),
        const SizedBox(height: 16),
        swatches('Skin tone', CoachPortrait.skins, 'skin'),
        const Text('Hair style'),
        Wrap(spacing: 8, children: [
          for (final h in CoachPortrait.hairStyles)
            ChoiceChip(
              label: Text(h),
              selected: coach['hairStyle'] == h,
              onSelected: (_) => set('hairStyle', h),
            ),
        ]),
        const SizedBox(height: 12),
        swatches('Hair color', CoachPortrait.hairColors, 'hairColor'),
        swatches('Shirt color', CoachPortrait.shirts, 'shirt'),
        SwitchListTile(
          title: const Text('Glasses'),
          value: coach['glasses'] == true,
          onChanged: (v) => set('glasses', v),
        ),
        SwitchListTile(
          title: const Text('Beard'),
          value: coach['beard'] == true,
          onChanged: (v) => set('beard', v),
        ),
        const SizedBox(height: 8),
        const Text('Personality', style: TextStyle(fontWeight: FontWeight.bold)),
        Wrap(spacing: 8, children: [
          for (final p in ['Gentle', 'Direct', 'Humorous'])
            ChoiceChip(
              label: Text(p),
              selected: coach['personality'] == p,
              onSelected: (_) => set('personality', p),
            ),
        ]),
        const SizedBox(height: 12),
        const Text('Traits', style: TextStyle(fontWeight: FontWeight.bold)),
        Wrap(spacing: 8, children: [
          for (final t in traitOptions)
            FilterChip(
              label: Text(t),
              selected: traits.contains(t),
              onSelected: (on) {
                final next = [...traits];
                if (on) { next.add(t); } else { next.remove(t); }
                set('traits', next);
              },
            ),
        ]),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: coach['talkStyle'],
          decoration: const InputDecoration(
              labelText: 'How they talk',
              hintText: 'Example: Plainspoken, a little humor, never lectures',
              border: OutlineInputBorder()),
          onChanged: (v) => set('talkStyle', v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: coach['story'],
          maxLines: 3,
          decoration: const InputDecoration(
              labelText: 'Their background / story',
              hintText: 'Who are they? What have they lived through?',
              border: OutlineInputBorder()),
          onChanged: (v) => set('story', v),
        ),
        const SizedBox(height: 16),
        Text('Voice speed: ${(coach['voiceRate'] as num? ?? 0.5).toStringAsFixed(2)}'),
        Slider(
          value: (coach['voiceRate'] as num? ?? 0.5).toDouble(), min: 0.2, max: 0.9,
          onChanged: (v) => set('voiceRate', v),
        ),
        Text('Voice pitch: ${(coach['voicePitch'] as num? ?? 1.0).toStringAsFixed(2)}'),
        Slider(
          value: (coach['voicePitch'] as num? ?? 1.0).toDouble(), min: 0.6, max: 1.6,
          onChanged: (v) => set('voicePitch', v),
        ),
        SwitchListTile(
          title: const Text('Coach speaks replies out loud'),
          value: coach['speak'] == true,
          onChanged: (v) => set('speak', v),
        ),
        const SizedBox(height: 8),
        const Text('Their voice', style: TextStyle(fontWeight: FontWeight.bold)),
        Wrap(spacing: 8, children: [
          for (final v in CompanionVoice.voiceChoices)
            ChoiceChip(
              label: Text(v['label']!),
              selected: (coach['voiceId'] ?? 'af_heart') == v['id'],
              onSelected: (_) => set('voiceId', v['id']),
            ),
        ]),
        _KokoroDownloadTile(),
        SwitchListTile(
          title: const Text('Keep my coach fully offline'),
          subtitle: const Text('Nothing you say leaves this phone. Local coach only.'),
          value: coach['offlineOnly'] == true,
          onChanged: (v) => set('offlineOnly', v),
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: widget.d['name'],
          decoration: const InputDecoration(labelText: 'Your first name (optional)', border: OutlineInputBorder()),
          onChanged: (v) async { widget.d['name'] = v; await widget.save(); },
        ),
      ]),
    );
  }
}


class _KokoroDownloadTile extends StatefulWidget {
  @override
  State<_KokoroDownloadTile> createState() => _KokoroDownloadTileState();
}

class _KokoroDownloadTileState extends State<_KokoroDownloadTile> {
  final kokoro = KokoroVoice();
  bool? downloaded;
  double? progress;

  @override
  void initState() {
    super.initState();
    kokoro.isDownloaded().then((v) { if (mounted) setState(() => downloaded = v); });
  }

  @override
  Widget build(BuildContext context) {
    if (downloaded == true) {
      return const ListTile(
        leading: Icon(Icons.record_voice_over),
        title: Text('Natural voice downloaded'),
        subtitle: Text('Your coach talks with the on-device Kokoro voice, free and offline.'),
      );
    }
    return ListTile(
      leading: const Icon(Icons.download),
      title: const Text('Download natural voice (about 132 MB)'),
      subtitle: Text(progress == null
          ? 'One-time download, Wi-Fi recommended. Then your coach sounds like a person, free and offline forever.'
          : 'Downloading... ${(progress! * 100).round()}%'),
      trailing: progress == null
          ? FilledButton(
              onPressed: () async {
                setState(() => progress = 0);
                final ok = await kokoro.download(
                    onProgress: (v) { if (mounted) setState(() => progress = v); });
                if (mounted) {
                  setState(() { downloaded = ok; progress = null; });
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(ok
                          ? 'Natural voice ready. Talk to your coach.'
                          : 'Download did not finish. Device voice still works, try again on Wi-Fi.')));
                }
              },
              child: const Text('Download'),
            )
          : const CircularProgressIndicator(),
    );
  }
}

class JournalPage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  const JournalPage({super.key, required this.d, required this.save});
  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  final stt = SpeechToText();
  final text = TextEditingController();
  bool listening = false;
  int secondsLeft = 600;
  Timer? timer;

  String get prompt => journalPrompts[DateTime.now().dayOfYear % journalPrompts.length];

  void startTimer() {
    timer?.cancel();
    setState(() => secondsLeft = 600);
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (secondsLeft <= 0) { t.cancel(); return; }
      setState(() => secondsLeft--);
    });
  }

  Future<void> listen() async {
    if (listening) { await stt.stop(); setState(() => listening = false); return; }
    if (!await stt.initialize()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Voice is not available here. Type your entry instead.')));
      }
      return;
    }
    setState(() => listening = true);
    await stt.listen(
      listenFor: const Duration(minutes: 10),
      onResult: (r) => setState(() => text.text = r.recognizedWords),
    );
  }

  Map<String, String> structure(String raw) {
    final sentences = raw.split(RegExp(r'(?<=[.!?])\s+')).where((s) => s.trim().isNotEmpty).toList();
    String pick(bool Function(String) f, String fallback) =>
        sentences.firstWhere(f, orElse: () => fallback);
    return {
      'happened': sentences.take(3).join(' '),
      'noticed': pick((s) => RegExp(r'felt|feel|noticed|realized', caseSensitive: false).hasMatch(s),
          'I showed up and told the truth about today.'),
      'carry': pick((s) => RegExp(r'tomorrow|will|want to|plan', caseSensitive: false).hasMatch(s),
          'One day at a time. Tomorrow gets the same effort.'),
      'line': sentences.isEmpty ? '' : sentences.reduce((a, b) => a.length > b.length ? a : b),
    };
  }

  Future<void> review() async {
    if (text.text.trim().isEmpty) return;
    if (isCrisis(text.text)) {
      await showDialog(context: context, builder: (_) => const AlertDialog(
        title: Text('Please reach out now'),
        content: Text(crisisReply),
      ));
    }
    final s = structure(text.text.trim());
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Review your entry'),
        content: SingleChildScrollView(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What happened\n${s['happened']}\n'),
            Text('What I noticed\n${s['noticed']}\n'),
            Text('Carry forward\n${s['carry']}\n'),
            Text('A line worth keeping\n${s['line']}'),
          ],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep editing')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save privately')),
        ],
      ),
    );
    if (ok == true) {
      (widget.d['journal'] as List).insert(0, {
        'at': DateTime.now().toIso8601String(),
        'prompt': prompt,
        ...s,
        'raw': text.text.trim(),
      });
      text.clear();
      timer?.cancel();
      await widget.save();
      setState(() {});
    }
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final entries = widget.d['journal'] as List;
    return ListView(children: [
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Ten-minute verbal journal', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const Text('Private. Stays on this phone. Talk it out, review it, then save.'),
        const SizedBox(height: 10),
        Text(prompt, style: const TextStyle(fontSize: 16, fontStyle: FontStyle.italic)),
        const SizedBox(height: 10),
        Row(children: [
          Chip(label: Text('${secondsLeft ~/ 60}:${(secondsLeft % 60).toString().padLeft(2, '0')}')),
          const SizedBox(width: 8),
          OutlinedButton(onPressed: startTimer, child: const Text('Start 10:00')),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: listen,
            icon: Icon(listening ? Icons.stop : Icons.mic),
            label: Text(listening ? 'Stop' : 'Talk'),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: text, maxLines: 6,
          decoration: const InputDecoration(
              hintText: 'Your words appear here. You can also type.',
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: review, child: const Text('Shape it into today\'s entry')),
      ])),
      if (entries.isEmpty)
        const Padding(padding: EdgeInsets.all(16), child: Text('No entries yet. Tonight is a fine first one.')),
      for (final e in entries)
        card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((e['at'] as String).substring(0, 10), style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(e['line'] ?? '', style: const TextStyle(fontStyle: FontStyle.italic)),
          const SizedBox(height: 6),
          Text(e['happened'] ?? ''),
        ])),
    ]);
  }
}

class CommunityPage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  final int soberDays;
  const CommunityPage({super.key, required this.d, required this.save, required this.soberDays});
  @override
  State<CommunityPage> createState() => _CommunityPageState();
}

class _CommunityPageState extends State<CommunityPage> {
  final backend = LocalCommunityBackend();
  Map<String, dynamic> get c => (widget.d['community'] as Map).cast<String, dynamic>();

  bool sellingFilter(String t) => RegExp(
          r'\b(sell|selling|buy|buying|source|sourcing|dealer|price per|grams?|pills? for sale)\b',
          caseSensitive: false)
      .hasMatch(t);

  Future<void> compose(String kind) async {
    final ctrl = TextEditingController();
    final body = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(kind == 'invite'
            ? 'Open invite'
            : kind == 'support'
                ? 'Need support'
                : kind == 'event'
                    ? 'Sober event'
                    : 'New post'),
        content: TextField(
          controller: ctrl, maxLines: 4,
          decoration: InputDecoration(
            hintText: kind == 'invite'
                ? 'Example: Dinner tonight 6pm, taco place on Main. Whoever wants to come, come.'
                : 'Share with your sober community...',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, ctrl.text.trim()), child: const Text('Post')),
        ],
      ),
    );
    if (body == null || body.isEmpty) return;
    if (sellingFilter(body)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('That looks like selling or sourcing, which is not allowed here.')));
      }
      return;
    }
    if (isCrisis(body) && mounted) {
      await showDialog(context: context, builder: (_) => const AlertDialog(
        title: Text('Before you post'), content: Text(crisisReply)));
    }
    final item = {
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'kind': kind,
      'author': (c['handle'] as String).isEmpty ? 'Anonymous' : c['handle'],
      'city': c['city'],
      'body': body,
      'at': DateTime.now().toIso8601String(),
      'rsvps': <dynamic>[],
      'replies': <dynamic>[],
    };
    if (kind == 'invite' || kind == 'event') {
      await backend.invite(item);
    } else {
      await backend.post(item);
    }
    widget.d['community'] = Store.data['community'];
    await widget.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final blocked = (c['blocked'] as List).cast<dynamic>();
    final reported = (c['reports'] as List).map((r) => (r as Map)['id']).toSet();
    final posts = (c['posts'] as List)
        .where((p) => !blocked.contains((p as Map)['author']) && !reported.contains(p['id']))
        .toList();
    final invites = (c['invites'] as List)
        .where((p) => !blocked.contains((p as Map)['author']))
        .toList();
    return ListView(children: [
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Sober community', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const Text('Pseudonym by default. City level only, never your exact location. '
            'Be kind, no selling or sourcing, no medical advice. Block anyone, silently, anytime.'),
        const SizedBox(height: 10),
        TextFormField(
          initialValue: c['handle'],
          decoration: const InputDecoration(labelText: 'Community handle', border: OutlineInputBorder()),
          onChanged: (v) async { c['handle'] = v; await widget.save(); },
        ),
        const SizedBox(height: 10),
        TextFormField(
          initialValue: c['city'],
          decoration: const InputDecoration(labelText: 'Your city or area (optional)', border: OutlineInputBorder()),
          onChanged: (v) async { c['city'] = v; await widget.save(); },
        ),
        SwitchListTile(
          title: const Text('Show me to sober people in my area'),
          value: c['optIn'] == true,
          onChanged: (v) async { c['optIn'] = v; await widget.save(); setState(() {}); },
        ),
      ])),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: () => compose('post'), icon: const Icon(Icons.edit), label: const Text('Post')),
          FilledButton.icon(onPressed: () => compose('invite'), icon: const Icon(Icons.restaurant), label: const Text('Open invite')),
          FilledButton.icon(onPressed: () => compose('event'), icon: const Icon(Icons.event), label: const Text('Event')),
          OutlinedButton.icon(onPressed: () => compose('support'), icon: const Icon(Icons.favorite), label: const Text('Need support')),
          OutlinedButton.icon(
            onPressed: () async {
              await backend.post({
                'id': DateTime.now().microsecondsSinceEpoch.toString(),
                'kind': 'milestone',
                'author': (c['handle'] as String).isEmpty ? 'Anonymous' : c['handle'],
                'city': c['city'],
                'body': '${widget.soberDays} days sober. One day at a time. Together.',
                'at': DateTime.now().toIso8601String(),
                'rsvps': <dynamic>[], 'replies': <dynamic>[],
              });
              widget.d['community'] = Store.data['community'];
              await widget.save();
              setState(() {});
            },
            icon: const Icon(Icons.emoji_events), label: const Text('Share milestone')),
        ]),
      ),
      const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('Open invites and events', style: TextStyle(fontWeight: FontWeight.bold))),
      if (invites.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
            child: Text('Nothing yet. Having a hard time? Post an open invite for dinner, coffee, or a walk. Whoever wants to come can show up.')),
      for (final p in invites) _postCard(p, isInvite: true),
      const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('Feed', style: TextStyle(fontWeight: FontWeight.bold))),
      if (posts.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
            child: Text('Your feed is quiet. Post your first win, or ask for support.')),
      for (final p in posts) _postCard(p),
      if (blocked.isNotEmpty)
        card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Blocked people', style: TextStyle(fontWeight: FontWeight.bold)),
          const Text('They do not get your posts, events, or invites, and cannot contact you.'),
          for (final b in blocked)
            ListTile(
              title: Text('$b'),
              trailing: TextButton(
                onPressed: () async {
                  (c['blocked'] as List).remove(b);
                  await widget.save();
                  setState(() {});
                },
                child: const Text('Unblock'),
              ),
            ),
        ])),
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Community data is local-first on this phone in this build. '
            'The backend interface is ready for a free-tier hosted community so people can connect across phones, still free forever.',
            style: TextStyle(fontSize: 12)),
      ),
    ]);
  }

  Widget _postCard(dynamic p, {bool isInvite = false}) {
    return card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('${p['author']}${(p['city'] ?? '').toString().isEmpty ? '' : ' · ${p['city']}'}',
            style: const TextStyle(fontWeight: FontWeight.bold))),
        Chip(label: Text(p['kind'] ?? 'post')),
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'block') await backend.block(p['author']);
            if (v == 'report') await backend.report(p['id'], 'reported in app');
            widget.d['community'] = Store.data['community'];
            await widget.save();
            setState(() {});
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'block', child: Text('Block this person')),
            PopupMenuItem(value: 'report', child: Text('Report post')),
          ],
        ),
      ]),
      Text(p['body'] ?? ''),
      const SizedBox(height: 8),
      if (isInvite)
        Row(children: [
          FilledButton.tonal(
            onPressed: () async {
              (p['rsvps'] as List).add(c['handle']);
              await widget.save();
              setState(() {});
            },
            child: Text('I\'m in (${(p['rsvps'] as List).length})'),
          ),
        ]),
      if (p['kind'] == 'support')
        Wrap(spacing: 8, children: [
          for (final q in ['You got this', 'One hour at a time', 'Call me', 'Proud of you'])
            ActionChip(
              label: Text(q),
              onPressed: () async {
                (p['replies'] as List).add(q);
                await widget.save();
                setState(() {});
              },
            ),
        ]),
      if ((p['replies'] as List).isNotEmpty)
        Text((p['replies'] as List).join(' · '), style: const TextStyle(fontSize: 12)),
    ]));
  }
}

class MorePage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  const MorePage({super.key, required this.d, required this.save});
  @override
  State<MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<MorePage> {
  String get today => DateTime.now().toIso8601String().substring(0, 10);
  Map<String, dynamic> get habits =>
      (widget.d['habits'] as Map).cast<String, dynamic>();
  Map<String, dynamic> get todayHabits =>
      (habits[today] as Map?)?.cast<String, dynamic>() ?? {'walk': false, 'water': 0, 'move': false};

  int habitStreak(String key) {
    var streak = 0;
    var day = DateTime.now();
    while (true) {
      final h = habits[day.toIso8601String().substring(0, 10)] as Map?;
      final done = key == 'water' ? ((h?['water'] ?? 0) as num) >= 4 : h?[key] == true;
      if (!done) break;
      streak++;
      day = day.subtract(const Duration(days: 1));
    }
    return streak;
  }

  Future<void> setHabit(String key, dynamic value) async {
    final h = todayHabits;
    h[key] = value;
    habits[today] = h;
    await widget.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final h = todayHabits;
    final recipe = recipes[DateTime.now().dayOfYear % recipes.length];
    final idea = boredomIdeas[Random(DateTime.now().dayOfYear).nextInt(boredomIdeas.length)];
    return ListView(children: [
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Exercise coach', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const Text('Gentle, shame-free movement. Not medical advice. Stop if anything hurts.'),
        CheckboxListTile(
          title: Text('Walk today (streak: ${habitStreak('walk')} days)'),
          subtitle: const Text('Ten minutes counts. Around the block is a win.'),
          value: h['walk'] == true,
          onChanged: (v) => setHabit('walk', v ?? false),
        ),
        CheckboxListTile(
          title: Text('Move your body (streak: ${habitStreak('move')} days)'),
          subtitle: const Text('Pushups, squats, stretching, dancing in the kitchen.'),
          value: h['move'] == true,
          onChanged: (v) => setHabit('move', v ?? false),
        ),
        Row(children: [
          Expanded(child: Text('Water: ${h['water'] ?? 0} glasses (streak: ${habitStreak('water')} days)')),
          IconButton(onPressed: () => setHabit('water', ((h['water'] ?? 0) as num) + 1),
              icon: const Icon(Icons.add_circle)),
        ]),
        const Text('Turn a walk into an open invite from the Community tab. Company makes it easier.'),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('I\'m bored, give me an idea', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height: 6),
        Text(idea.title, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('${idea.detail}\n${idea.cost} · ${idea.minutes} · ${idea.indoor ? 'Indoor' : 'Outdoor'}'),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => setState(() {}),
          child: const Text('Another idea'),
        ),
        const Text('Cheap or free, sober-friendly. Post it as an open invite and bring people along.'),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Recipe of the day', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        Text('${recipe.name} · ${recipe.time} · ${recipe.cost}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Ingredients: ${recipe.ingredients.join(', ')}'),
        for (var i = 0; i < recipe.steps.length; i++) Text('${i + 1}. ${recipe.steps[i]}'),
      ])),
      ExpansionTile(
        title: const Text('All recipes'),
        children: [
          for (final r in recipes)
            ListTile(
              title: Text(r.name),
              subtitle: Text('${r.time} · ${r.cost}\n${r.ingredients.join(', ')}'),
            ),
        ],
      ),
      ExpansionTile(
        title: const Text('All boredom ideas'),
        children: [
          for (final b in boredomIdeas)
            ListTile(title: Text(b.title), subtitle: Text('${b.detail}\n${b.cost} · ${b.minutes}')),
        ],
      ),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Settings and your data', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: '${widget.d['dailySpend'] ?? 0}',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Money you used to spend per day (\$)', border: OutlineInputBorder()),
          onChanged: (v) async {
            widget.d['dailySpend'] = double.tryParse(v) ?? 0;
            await widget.save();
          },
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: Store.exportJson()));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Your data copied. Paste it somewhere safe.')));
            }
          },
          child: const Text('Export my data (copy JSON)'),
        ),
        OutlinedButton(
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (_) => AlertDialog(
                title: const Text('Delete everything?'),
                content: const Text('Journal, streak, coach, community, all of it, gone from this phone.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
                ],
              ),
            );
            if (ok == true) {
              await Store.deleteAll();
              widget.d
                ..clear()
                ..addAll(defaults());
              await widget.save();
              setState(() {});
            }
          },
          child: const Text('Delete all my data'),
        ),
        const SizedBox(height: 12),
        const Text(
            'Second Chance is free forever: no paywall, no ads, no monetization. '
            'It runs on free tiers and local-first private data, with a scaling plan that keeps it free as it grows.\n\n'
            'Designed and built by Timothy Lee Alderman.\n'
            'One day at a time. Together.\n\n'
            'Peer support only, not medical advice, therapy, or sponsorship. Crisis: call or text 988.'),
      ])),
    ]);
  }
}
