import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'coach.dart';
import 'conversation.dart';
import 'crisis_help.dart';
import 'content.dart';
import 'habits.dart';
import 'home_page.dart';
import 'safety.dart';
import 'portrait.dart';
import 'store.dart';
import 'theme.dart';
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
      theme: appTheme(),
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
  bool _startTalking = false;
  Map<String, dynamic> d = {...defaults(), ...Store.data};
  Future<void> save() async {
    await Store.save(d);
    if (mounted) setState(() {});
  }

  void _open(int page, {bool talk = false}) => setState(() {
        tab = page;
        _startTalking = talk;
      });

  DateTime? get soberStart =>
      d['soberStart'] == null ? null : DateTime.parse(d['soberStart']);
  int get soberDays =>
      soberStart == null ? 0 : DateTime.now().difference(soberStart!).inDays;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(d: d, save: save, openCoach: () => _open(1, talk: true), soberDays: soberDays),
      CoachPage(d: d, save: save, soberDays: soberDays, startTalking: _startTalking),
      JournalPage(d: d, save: save),
      CommunityPage(d: d, save: save, soberDays: soberDays),
      MorePage(d: d, save: save),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Second Chance', style: TextStyle(fontFamily: displayFont, fontSize: 22))),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: Palette.flare, foregroundColor: Palette.midnight),
              icon: const Icon(Icons.call),
              label: const Text('Help'),
              onPressed: () => showCrisisHelp(context),
            ),
          ),
        ],
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: _open,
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

class CoachPage extends StatefulWidget {
  final Map<String, dynamic> d;
  final Future<void> Function() save;
  final int soberDays;

  /// Opened by a talk button: start listening without another tap.
  final bool startTalking;
  const CoachPage(
      {super.key, required this.d, required this.save, required this.soberDays, this.startTalking = false});
  @override
  State<CoachPage> createState() => _CoachPageState();
}

class _CoachPageState extends State<CoachPage> {
  static const _keptMessages = 60;
  static const _starters = [
    'I am having a craving',
    'Rough day',
    'I slipped',
    'I cannot sleep',
    'I need a reason to keep going',
  ];
  final voice = CompanionVoice();

  /// Goes up with every new message, interruption and stop, so a reply that
  /// is still arriving knows it is no longer the one being waited for.
  int _turn = 0;
  int _micFailures = 0;

  /// Closes the microphone when nobody has said a word for this long.
  static const _quietLimit = Duration(minutes: 5);
  Timer? _quiet;
  late final AppLifecycleListener _lifecycle;
  final stt = SpeechToText();
  final input = TextEditingController();
  final scroll = ScrollController();
  bool conversationOn = false;
  bool listening = false;
  bool speaking = false;
  String status = 'Tap Talk once, then just talk. I keep listening until you tap Stop.';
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
  List<dynamic> get msgs => widget.d['chat'] as List;

  @override
  void initState() {
    super.initState();
    voice.init(coach);
    _scrollToEnd();
    _checkNaturalVoice(autoPromptOnWifi: !widget.startTalking);
    _lifecycle = AppLifecycleListener(onHide: () {
      if (conversationOn) _endConversation('I stopped listening when you left the app. Tap Talk to pick it back up.');
    });
    if (widget.startTalking) {
      WidgetsBinding.instance.addPostFrameCallback((_) => toggleConversation());
    }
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
    _turn++;
    _quiet?.cancel();
    _lifecycle.dispose();
    _keepScreenOn(false);
    stt.cancel();
    bargeIn.stop();
    voice.stop();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  CoachContext get _ctx {
    final about = widget.d['aboutMe'] as Map;
    final mine = msgs.where((m) => m['who'] == 'me');
    return CoachContext(
      widget.d['name'] ?? '',
      coach['name'] ?? 'Sam',
      coach['personality'] ?? 'Gentle',
      widget.soberDays,
      callsYou: coach['callsYou'] ?? '',
      talkStyle: coach['talkStyle'] ?? '',
      story: coach['story'] ?? '',
      traits: ((coach['traits'] as List?) ?? []).map((e) => '$e').toList(),
      why: about['why'] ?? '',
      triggers: about['triggers'] ?? '',
      helps: about['helps'] ?? '',
      lastSaid: mine.isEmpty ? '' : mine.last['text'],
      turn: mine.length,
    );
  }

  Future<void> send(String text) async {
    final said = text.trim();
    if (said.isEmpty) return;
    final turn = ++_turn;
    bool current() => mounted && turn == _turn;
    final ctx = _ctx;
    final persona = PersonaPacket(
        ctx, [for (final m in msgs) {'who': '${m['who']}', 'text': '${m['text']}'}]);
    final wantSpeak = coach['speak'] == true || conversationOn;
    final install = installId(widget.d);
    final reply = <String, dynamic>{'who': 'coach', 'text': ''};
    input.clear();
    _quiet?.cancel();
    _quiet = null;
    if (listening) {
      listening = false;
      stt.cancel();
    }
    // Not awaited: the words on screen never wait for the audio player.
    voice.stop();
    setState(() {
      msgs.add({'who': 'me', 'text': said});
      status = '${coach['name']} is thinking...';
      speaking = wantSpeak;
    });
    _scrollToEnd();
    await widget.save();

    final chunker = SentenceChunker();
    final spoken = <Future<void>>[];
    Timer? filler;
    if (wantSpeak && safetyKind(said) == null) {
      filler = Timer(const Duration(milliseconds: 1500), () {
        if (current()) spoken.add(voice.speak(_fillers[_fillerIx++ % _fillers.length]));
      });
    }
    if (conversationOn) bargeIn.start(onBargeIn: () { if (speaking) interrupt(); });
    ReplySource? source;
    await for (final part in coachReply(
      text: said,
      ctx: ctx,
      cloud: coach['offlineOnly'] == true
          ? null
          : (t) => cloudCoachTokens(input: t, persona: persona, install: install),
    )) {
      if (!current()) break;
      if (source == null) {
        msgs.add(reply);
        if (part.source == ReplySource.safety) reply['safety'] = true;
      }
      source = part.source;
      setState(() {
        reply['text'] += part.text;
        status = switch (part.source) {
          ReplySource.phone => 'Answered by the coach on this phone.',
          _ when bargeIn.active => 'Just start talking to cut in.',
          _ => wantSpeak ? 'Tap Interrupt to cut in.' : 'Your turn.',
        };
      });
      _scrollToEnd();
      if (wantSpeak) {
        for (final chunk in chunker.add(part.text)) {
          filler?.cancel();
          spoken.add(voice.speak(chunk));
        }
      }
    }
    filler?.cancel();
    reply['text'] = '${reply['text']}'.trim();
    if (msgs.length > _keptMessages) msgs.removeRange(0, msgs.length - _keptMessages);
    await Store.save(widget.d);
    final tail = chunker.flush();
    if (wantSpeak && tail != null && current()) spoken.add(voice.speak(tail));
    await Future.wait(spoken);
    if (!current()) return;
    await bargeIn.stop();
    if (!current()) return;
    setState(() => speaking = false);
    await _listen();
  }

  void _scrollToEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });

  Future<void> _clearChat() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear this conversation?'),
        content: const Text('Your coach forgets what was said here. What you wrote in Design your coach stays.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok != true) return;
    _turn++;
    voice.stop();
    msgs.clear();
    await widget.save();
    if (mounted) setState(() => speaking = false);
  }

  Future<void> interrupt() async {
    _turn++;
    await bargeIn.stop();
    await voice.stop();
    if (mounted) setState(() { speaking = false; status = 'Okay, I am listening.'; });
    await _listen();
  }

  /// Talk button: triggers the Android microphone permission request through
  /// speech_to_text, then holds a real conversation loop: listen, transcribe,
  /// coach answers out loud, listen again, until Stop.
  Future<void> toggleConversation() async {
    if (conversationOn) {
      await _endConversation('Conversation stopped. Tap Talk anytime.');
      return;
    }
    final available = await stt.initialize();
    // The plugin is shared by every page and keeps its first listeners.
    stt.errorListener = _onMicError;
    stt.statusListener = _onMicStatus;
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
    _micFailures = 0;
    setState(() => conversationOn = true);
    _keepScreenOn(true);
    KokoroVoice.ensureVadModel();
    await _listen();
  }

  /// The phone going to sleep would end the talk.
  Future<void> _keepScreenOn(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } on PlatformException catch (e) {
      debugPrint('keep screen on failed: ${e.code}');
    }
  }

  Future<void> _endConversation(String message) async {
    _turn++;
    setState(() {
      conversationOn = false;
      listening = false;
      speaking = false;
      status = message;
    });
    _quiet?.cancel();
    _quiet = null;
    _keepScreenOn(false);
    await stt.cancel();
    await bargeIn.stop();
    await voice.stop();
  }

  Future<void> _listenAgain(Duration wait) async {
    setState(() => listening = false);
    await Future.delayed(wait);
    await _listen();
  }

  /// Android closes the microphone by itself after a few quiet seconds.
  void _onMicStatus(String s) {
    if (mounted && s == SpeechToText.doneStatus && listening) {
      _listenAgain(const Duration(milliseconds: 300));
    }
  }

  /// Silence is not a failure, though Android reports it as an error.
  void _onMicError(SpeechRecognitionError e) {
    if (!mounted || !conversationOn || speaking) return;
    if (e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout') {
      _listenAgain(const Duration(milliseconds: 300));
    } else {
      _micFailed(e.errorMsg);
    }
  }

  void _micFailed(String why) {
    if (++_micFailures > 3 || why == 'error_permission') {
      _endConversation('Microphone hiccup ($why). Tap Talk to try again, or type below.');
    } else {
      _listenAgain(const Duration(seconds: 1));
    }
  }

  Future<void> _listen() async {
    if (!mounted || !conversationOn || listening || speaking) return;
    _quiet ??= Timer(_quietLimit,
        () => _endConversation('I stopped listening because it got quiet. Tap Talk when you are ready.'));
    setState(() {
      listening = true;
      status = 'Your turn. Take your time, ${coach['name']} is listening.';
    });
    try {
      // The plugin leaves the timers of the last listen running otherwise.
      await stt.cancel();
      if (!mounted || !listening) return;
      await stt.listen(
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(minutes: 2),
          pauseFor: const Duration(seconds: 10),
          partialResults: true,
        ),
        onResult: _onHeard,
      );
    } on ListenFailedException catch (e) {
      debugPrint('listen failed: ${e.message}');
      if (mounted && conversationOn) _micFailed('${e.message}');
    }
  }

  void _onHeard(SpeechRecognitionResult r) {
    if (!mounted || !conversationOn || !listening) return;
    _micFailures = 0;
    _quiet?.cancel();
    _quiet = null;
    input.text = r.recognizedWords;
    if (!r.finalResult) {
      // Plenty of time to start talking, a shorter pause to finish.
      if (stt.isListening) stt.changePauseFor(const Duration(milliseconds: 1800));
      return;
    }
    if (r.recognizedWords.trim().isEmpty) {
      _listenAgain(const Duration(milliseconds: 300));
      return;
    }
    setState(() => listening = false);
    send(r.recognizedWords);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      card(context, Row(children: [
        CoachPortrait(coach: coach, size: 56),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(coach['name'] ?? 'Sam',
              style: headingStyle),
          const Text('AI peer coach. Not a therapist or sponsor. Crisis: 988.',
              style: TextStyle(fontSize: 14)),
        ])),
        if (msgs.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Clear this conversation',
            onPressed: _clearChat,
          ),
        IconButton(
          icon: const Icon(Icons.tune),
          tooltip: 'Design your coach',
          onPressed: () async {
            await Navigator.push(context,
                MaterialPageRoute(builder: (_) => CoachSettings(d: widget.d, save: widget.save)));
            await voice.applyChoice(coach);
            if (mounted) setState(() {});
          },
        ),
      ])),
      Expanded(
        child: msgs.isEmpty
            ? Center(child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(color: Palette.brass, shape: BoxShape.circle),
                    child: ClipOval(child: CoachPortrait(coach: coach, size: 150)),
                  ),
                  const SizedBox(height: 14),
                  Text(
                      'Hey${(coach['callsYou'] ?? '').toString().isEmpty ? '' : ' ${coach['callsYou']}'}, I am ${coach['name']}. Tap Talk once and talk to me like a person. I answer out loud and keep listening.',
                      textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                    for (final s in _starters) ActionChip(label: Text(s), onPressed: () => send(s)),
                  ]),
                  const SizedBox(height: 14),
                  Text(
                      coach['offlineOnly'] == true
                          ? 'Offline: nothing you say here leaves this phone.'
                          : 'When you are online, what you say here goes to an AI service that writes the reply. '
                              'It is not stored there. To keep everything on this phone, turn on offline in Design your coach.',
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
                ])))
            : ListView.builder(
                controller: scroll,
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
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m['text'],
                              style: TextStyle(
                                  fontSize: 17, color: mine ? Palette.midnight : Palette.bone)),
                          if (m['safety'] == true) ...[
                            const SizedBox(height: 8),
                            const CrisisButtons(),
                          ],
                        ]),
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
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Natural voice not downloaded yet',
                    style: headingStyle),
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
            style: const TextStyle(fontSize: 14),
            textAlign: TextAlign.center),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(children: [
          Row(children: [
            Expanded(child: SizedBox(height: 60, child: FilledButton.icon(
              onPressed: toggleConversation,
              style: FilledButton.styleFrom(
                  textStyle: const TextStyle(fontFamily: displayFont, fontSize: 20)),
              icon: Icon(conversationOn ? Icons.stop : Icons.mic, size: 28),
              label: Text(conversationOn ? 'Stop' : 'Talk'),
            ))),
            if (speaking) ...[
              const SizedBox(width: 10),
              SizedBox(height: 60, child: OutlinedButton.icon(
                onPressed: interrupt,
                icon: const Icon(Icons.front_hand),
                label: const Text('Interrupt'),
              )),
            ],
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: input,
            textInputAction: TextInputAction.send,
            decoration: InputDecoration(
                hintText: listening ? 'Listening...' : 'Or type to ${coach['name']}...',
                suffixIcon: IconButton(
                    onPressed: () => send(input.text), tooltip: 'Send', icon: const Icon(Icons.send))),
            onSubmitted: (v) => send(v),
          ),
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

    final look = AvatarLook.of(coach);
    Future<void> wear(AvatarLook next) => set('look', next.toJson());

    /// One row of choices for a part: a small picture of the person wearing
    /// each one, or a dot when the part is only a color.
    Widget picker(String label, String part, {Map<Object, Color>? colors}) {
      final options = AvatarLook.choices[part]!;
      final size = colors == null ? 76.0 : 48.0;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$label: ${options[look[part]]}'),
        const SizedBox(height: 6),
        SizedBox(
          height: size,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final MapEntry(key: option, value: name) in options.entries)
              Semantics(
                label: '$label: $name',
                button: true,
                selected: look[part] == option,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => wear(look.change(part, option)),
                  child: Container(
                    width: size,
                    margin: const EdgeInsets.only(right: 10),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(size * (colors == null ? 0.18 : 0.5)),
                      border: Border.all(
                          color: look[part] == option ? Palette.brass : Palette.seam,
                          width: look[part] == option ? 4 : 1),
                    ),
                    child: colors == null
                        ? AvatarView(look: look.change(part, option), size: size, label: name)
                        : DecoratedBox(
                            decoration: BoxDecoration(color: colors[option], shape: BoxShape.circle)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 14),
      ]);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Design your coach', style: headingStyle)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(children: [
            CoachPortrait(key: const Key('coach-preview'), coach: coach, size: 168),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Design someone you feel good talking to.'),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => wear(AvatarLook.surprise(Random())),
                icon: const Icon(Icons.casino),
                label: const Text('Surprise me'),
              ),
            ])),
          ]),
        ),
        Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
        picker('Face', 'face'),
        picker('Skin tone', 'skin', colors: AvatarLook.skinColors),
        picker('Hair', 'hair'),
        picker('Hair color', 'hairColor', colors: AvatarLook.hairColors),
        picker('Facial hair', 'beard'),
        picker('Eyes', 'eyes', colors: AvatarLook.eyeColors),
        picker('Glasses', 'glasses'),
        picker('Clothes', 'top'),
        picker('Clothes color', 'topColor', colors: AvatarLook.topColors),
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
        const SizedBox(height: 8),
        const Text('Personality', style: headingStyle),
        Wrap(spacing: 8, children: [
          for (final p in ['Gentle', 'Direct', 'Humorous'])
            ChoiceChip(
              label: Text(p),
              selected: coach['personality'] == p,
              onSelected: (_) => set('personality', p),
            ),
        ]),
        const SizedBox(height: 12),
        const Text('Traits', style: headingStyle),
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
        const SizedBox(height: 20),
        const Text('What your coach remembers about you', style: headingStyle),
        const Text('All optional. Kept on this phone, and sent along with your messages when your coach is online.',
            style: TextStyle(fontSize: 14)),
        for (final (key, label, hint) in const [
          ('why', 'Why I am doing this', 'Example: my daughter, my health, waking up clear'),
          ('triggers', 'What sets me off', 'Example: payday, arguments, being alone at night'),
          ('helps', 'What helps me', 'Example: a walk, calling Mike, a cold shower'),
        ]) ...[
          const SizedBox(height: 12),
          TextFormField(
            initialValue: (widget.d['aboutMe'] as Map)[key],
            maxLength: 300,
            maxLines: null,
            decoration: InputDecoration(
                labelText: label, hintText: hint, border: const OutlineInputBorder()),
            onChanged: (v) async {
              (widget.d['aboutMe'] as Map)[key] = v.trim();
              await widget.save();
            },
          ),
        ],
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
        const Text('Their voice', style: headingStyle),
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
        ])),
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
  late final text = TextEditingController(text: widget.d['journalDraft'])
    ..addListener(_keepDraft);
  bool listening = false;
  int secondsLeft = 600;
  Timer? timer;

  String get prompt => journalPrompts[DateTime.now().dayOfYear % journalPrompts.length];

  void _keepDraft() {
    if (widget.d['journalDraft'] == text.text) return;
    widget.d['journalDraft'] = text.text;
    Store.save(widget.d);
  }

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
    final ready = await stt.initialize();
    // The plugin is shared by every page and keeps its first listeners.
    stt.errorListener = null;
    stt.statusListener = (s) {
      if (mounted && s != SpeechToText.listeningStatus) setState(() => listening = false);
    };
    if (!ready) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Voice is not available here. Type your entry instead.')));
      }
      return;
    }
    setState(() => listening = true);
    // Talking again adds to the entry instead of replacing it.
    final before = text.text.trim();
    await stt.listen(
      listenOptions: SpeechListenOptions(listenFor: const Duration(minutes: 10)),
      onResult: (r) {
        if (mounted) text.text = [before, r.recognizedWords].where((t) => t.isNotEmpty).join(' ');
      },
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
    final danger = safetyKind(text.text);
    if (danger != null) {
      await showCrisisHelp(context, title: 'Please reach out now', text: safetyReply(danger));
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
  void dispose() {
    timer?.cancel();
    stt.stop();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.d['journal'] as List;
    return ListView(children: [
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Ten-minute verbal journal', style: headingStyle),
        const Text('Private. Stays on this phone. Talk it out, review it, then save.'),
        const SizedBox(height: 10),
        Text(prompt, style: const TextStyle(fontSize: 16, fontStyle: FontStyle.italic)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Chip(label: Text('${secondsLeft ~/ 60}:${(secondsLeft % 60).toString().padLeft(2, '0')}')),
          OutlinedButton(onPressed: startTimer, child: const Text('Start 10:00')),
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
    final danger = safetyKind(body);
    if (danger != null && mounted) {
      await showCrisisHelp(context, title: 'Before you post', text: safetyReply(danger));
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
        const Text('Sober community', style: headingStyle),
        const Text('Pseudonym by default. City level only, never your exact location. '
            'Be kind, no selling or sourcing, no medical advice. Block anyone, silently, anytime.'),
        const SizedBox(height: 10),
        const Text('Heads up: the shared community is not connected yet. Posts and invites are saved on '
            'this phone only. Nobody else can see them. If you need somebody now, talk to your coach, '
            'call someone you trust, or call or text 988.',
            style: TextStyle(fontWeight: FontWeight.bold)),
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
          child: Text('Open invites and events', style: headingStyle)),
      if (invites.isEmpty)
        const Padding(padding: EdgeInsets.all(16),
            child: Text('Nothing yet. Having a hard time? Post an open invite for dinner, coffee, or a walk. Whoever wants to come can show up.')),
      for (final p in invites) _postCard(p, isInvite: true),
      const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('Feed', style: headingStyle)),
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
        Text((p['replies'] as List).join(' · '), style: const TextStyle(fontSize: 14)),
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
  int _ideaOffset = 0;
  String get today => DateTime.now().toIso8601String().substring(0, 10);
  Map<String, dynamic> get habits =>
      (widget.d['habits'] as Map).cast<String, dynamic>();
  Map<String, dynamic> get todayHabits =>
      (habits[today] as Map?)?.cast<String, dynamic>() ?? {'walk': false, 'water': 0, 'move': false};

  int streak(String key) => habitStreak(habits, key, DateTime.now());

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
    final idea = boredomIdeas[(DateTime.now().dayOfYear + _ideaOffset) % boredomIdeas.length];
    return ListView(children: [
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Exercise coach', style: headingStyle),
        const Text('Gentle, shame-free movement. Not medical advice. Stop if anything hurts.'),
        CheckboxListTile(
          title: Text('Walk today (streak: ${streak('walk')} days)'),
          subtitle: const Text('Ten minutes counts. Around the block is a win.'),
          value: h['walk'] == true,
          onChanged: (v) => setHabit('walk', v ?? false),
        ),
        CheckboxListTile(
          title: Text('Move your body (streak: ${streak('move')} days)'),
          subtitle: const Text('Pushups, squats, stretching, dancing in the kitchen.'),
          value: h['move'] == true,
          onChanged: (v) => setHabit('move', v ?? false),
        ),
        Row(children: [
          Expanded(child: Text('Water: ${h['water'] ?? 0} glasses (streak: ${streak('water')} days)')),
          IconButton(onPressed: () => setHabit('water', ((h['water'] ?? 0) as num) + 1),
              icon: const Icon(Icons.add_circle)),
        ]),
        const Text('Turn a walk into an open invite from the Community tab. Company makes it easier.'),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('I\'m bored, give me an idea', style: headingStyle),
        const SizedBox(height: 6),
        Text(idea.title, key: const Key('boredom-idea'), style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('${idea.detail}\n${idea.cost} · ${idea.minutes} · ${idea.indoor ? 'Indoor' : 'Outdoor'}'),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => setState(() => _ideaOffset++),
          child: const Text('Another idea'),
        ),
        const Text('Cheap or free, sober-friendly. Post it as an open invite and bring people along.'),
      ])),
      card(context, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Recipe of the day', style: headingStyle),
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
        const Text('Settings and your data', style: headingStyle),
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
                content: const Text('Journal, streak, coach, conversation, community, all of it, gone from this phone.'),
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
