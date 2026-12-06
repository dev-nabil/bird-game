import 'package:flutter/material.dart';

import 'courses.dart';
import 'flight_scene.dart';
import 'story_painter.dart';

enum StoryFilm { opening, reunion }

const storyTitle = 'তিনটি ডাক';
const storySubtitle = 'একটি মাছরাঙার গল্প';
const storyAnswer = 'আর একটি উত্তর';
const skipStory = 'এগিয়ে যান';
const resumeJourney = 'উড়তে থাকুন';

/// The three chicks, eldest first, matching the cells of `story-family.webp`.
const jhilik = 'ঝিলিক', megla = 'মেঘলা', tuku = 'টুকু';

/// Seconds of valley prologue before the Crown. Every later scene of the
/// opening keeps its own timing and simply starts this much later.
const prologue = 11.6;
const routeStart = prologue + 10.6, routeEnd = prologue + 24.6;
const openingLength = prologue + 32, reunionLength = 16.5;

/// Where the reunion's closing title card appears.
const _endCard = 14.6;

/// [words] index [i] with what follows it: nothing at the end, a line break
/// after a full sentence (so two short sentences sit on their own lines),
/// otherwise a space.
String wordWithBreak(List<String> words, int i) => i == words.length - 1
    ? words[i]
    : words[i].endsWith('।')
    ? '${words[i]}\n'
    : '${words[i]} ';

/// Minimum time a caption needs on screen to be read comfortably.
double readingTime(String text) =>
    1 + .33 * text.split(' ').where((w) => w.isNotEmpty).length;

String banglaDigits(int n) =>
    n.toString().split('').map((c) => '০১২৩৪৫৬৭৮৯'[int.parse(c)]).join();
double _unit(double x) => x.clamp(0.0, 1.0);
double _smooth(double x) {
  final t = _unit(x);
  return t * t * (3 - 2 * t);
}

double _between(double t, double a, double b) => _unit((t - a) / (b - a));

double _routePosition(double t) => 1 - _between(t, routeStart, routeEnd);
int storyLevel(double t) =>
    1 + ((Course.crown.level - 1) * _routePosition(t)).round();

enum StoryBeat {
  card(storyTitle, storySubtitle),
  dawn(
    'প্রতি ভোরে',
    '$jhilik আর $megla একসঙ্গে ডাকে। একটু থেমে $tuku, ছোটটা বরাবরই দেরি করে।',
  ),
  silence('এক ভোরে কোনো ডাক এল না', 'ফাঁকা আকাশে দুলছে শুধু একটা নীল পালক।'),
  nest('অনেক দূর থেকে', 'মুকুটদুর্গের খাঁচায় দুটো ডাক… তারপর তৃতীয়টা।'),
  guards('ডানার ছায়া', 'এক ডানা দূরে, তখনই দুই প্রহরী এল।'),
  blow('এক ঝাপটায়', 'ডাকগুলো দূরে মিলিয়ে গেল।'),
  orbits('নক্ষত্রের ঘূর্ণি', 'ফেরার পথের প্রতিটা ফটক সে মনে রাখল।'),
  furnace('লাভার ফটক', 'আগুনের নদী পেরিয়েও কানে বাজছে $tukuর ডাক।'),
  passes('বরফের দুই পথ', 'যত দূরে যায়, ডাকগুলো তত জোরে মনে পড়ে।'),
  landing('ফিরে যাবই', 'পালকে এখনও ওদের গন্ধ। চোখ মুকুটের দিকে।'),
  vow('আসছি', 'একবার, দুবার… একটু থেমে, তিনবার ডাকল মাছরাঙা।'),
  unlock('শেষ বাঁধন', 'মাছরাঙার ঠোঁট ছুঁতেই সোনালি খাঁচা খুলে গেল।'),
  two('দুটো ডাক', '$jhilik আর $megla উড়ে এল, একসঙ্গে।'),
  wait('আর $tuku?', 'বাসাটা চুপ। তারপর, একটু থেমে, তৃতীয় ডাক।'),
  together(
    'এবার সবাই একসঙ্গে',
    '$tuku এবারও এল সবার শেষে। এবার কেউ পিছিয়ে রইল না।',
  );

  const StoryBeat(this.title, this.caption);
  final String title, caption;
  bool get onRoute => this == orbits || this == furnace || this == passes;
  bool get inPrologue => this == dawn || this == silence;
}

StoryBeat storyBeat(StoryFilm film, double t) {
  if (film == StoryFilm.reunion) {
    return t < 3.8
        ? StoryBeat.unlock
        : t < 7.0
        ? StoryBeat.two
        : t < 10.6
        ? StoryBeat.wait
        : StoryBeat.together;
  }
  if (t < 2.6) return StoryBeat.card;
  if (t < 7.8) return StoryBeat.dawn;
  if (t < prologue) return StoryBeat.silence;
  if (t < prologue + 4.4) return StoryBeat.nest;
  if (t < prologue + 8) return StoryBeat.guards;
  if (t < routeStart) return StoryBeat.blow;
  if (t < routeEnd) {
    final level = storyLevel(t);
    return level >= 54
        ? StoryBeat.orbits
        : level >= 27
        ? StoryBeat.furnace
        : StoryBeat.passes;
  }
  return t < prologue + 28.4 ? StoryBeat.landing : StoryBeat.vow;
}

/// Sound cues of each film, in order. Music sections are separate files so
/// each stays well inside SoundPool's sample size limit.
List<(double, String)> storyCues(StoryFilm film) => film == StoryFilm.opening
    ? const [
        (.05, 'theme_dawn'),
        (3.8, 'nest_call'),
        (6.2, 'nest_call'),
        (7.9, 'theme_loss'),
        (prologue + 1.0, 'nest_call'),
        (prologue + 5.0, 'boss_roar'),
        (prologue + 8.1, 'wing_gust'),
        (prologue + 10.7, 'wind_theme'),
        (prologue + 24.8, 'theme_vow'),
        (prologue + 28.6, 'parent_calls'),
      ]
    : const [
        (.05, 'theme_reunion'),
        (2.4, 'shield'),
        (3.9, 'calls_two'),
        (8.6, 'call_last'),
        (10.0, 'home_call'),
      ];

class StoryCinema extends StatefulWidget {
  const StoryCinema({
    super.key,
    required this.art,
    required this.film,
    required this.onFinish,
    required this.onCue,
  });
  final FlightArt art;
  final StoryFilm film;
  final VoidCallback onFinish;
  final ValueChanged<String> onCue;
  @override
  State<StoryCinema> createState() => _StoryCinemaState();
}

class _StoryCinemaState extends State<StoryCinema>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final double length = widget.film == StoryFilm.opening
      ? openingLength
      : reunionLength;
  late final AnimationController clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (length * 1000).round()),
    animationBehavior: AnimationBehavior.preserve,
  );
  late final cues = storyCues(widget.film);
  late StoryBeat beat = storyBeat(widget.film, 0);
  double beatAt = 0, lastTime = -1;
  int level = Course.crown.level;
  bool finished = false;
  StoryPainter? scene;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    clock.addListener(_tick);
    clock.forward();
  }

  void _tick() {
    final time = clock.value * length;
    for (final cue in cues) {
      if (lastTime < cue.$1 && time >= cue.$1) widget.onCue(cue.$2);
    }
    lastTime = time;
    final next = storyBeat(widget.film, time), current = storyLevel(time);
    if (next != beat ||
        (next.onRoute && current != level) ||
        clock.value == 1) {
      setState(() {
        if (next != beat) beatAt = time;
        beat = next;
        level = current;
      });
    }
    if (clock.value == 1 && widget.film == StoryFilm.opening) _finish();
  }

  void _finish() {
    if (finished) return;
    finished = true;
    clock.stop();
    widget.onFinish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!finished && clock.value < 1) clock.forward();
    } else {
      clock.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scene?.disposeLabels();
    clock.dispose();
    super.dispose();
  }

  String? get _label {
    if (beat == StoryBeat.card) return null;
    if (beat.inPrologue) return '${Course.valley.title}  ·  অনেক আগে';
    final place = Course.at(
      beat.onRoute
          ? level
          : (beat == StoryBeat.landing ||
                beat == StoryBeat.vow ||
                beat == StoryBeat.together)
          ? 1
          : Course.crown.level,
    );
    final number = beat.onRoute ? level : place.level;
    return 'লেভেল ${banglaDigits(number)}  ·  ${place.title}';
  }

  @override
  Widget build(BuildContext context) {
    final reunion = widget.film == StoryFilm.reunion;
    final still = MediaQuery.disableAnimationsOf(context);
    final narrow = MediaQuery.sizeOf(context).width < 355;
    if (scene?.still != still ||
        scene?.art != widget.art ||
        scene?.film != widget.film) {
      scene?.disposeLabels();
      scene = StoryPainter(
        widget.art,
        widget.film,
        clock,
        length,
        still: still,
      );
    }
    final label = _label;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: CustomPaint(painter: scene)),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.05,
                colors: [Colors.transparent, Color(0x8c050f16)],
                stops: [.55, 1],
              ),
            ),
          ),
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, .17, .55, .78, 1],
                colors: [
                  Color(0x66091822),
                  Colors.transparent,
                  Colors.transparent,
                  Color(0xc5091822),
                  Color(0xff091822),
                ],
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: _Letterbox(clock: clock, length: length, still: still),
        ),
        IgnorePointer(
          child: _TitleCard(
            clock: clock,
            length: length,
            film: widget.film,
            still: still,
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!reunion || clock.value < 1)
                  Align(
                    alignment: Alignment.topRight,
                    child: TextButton.icon(
                      onPressed: _finish,
                      style: TextButton.styleFrom(
                        foregroundColor: _paper,
                        backgroundColor: _ink.withValues(alpha: .55),
                        minimumSize: const Size(48, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: const StadiumBorder(
                          side: BorderSide(color: Color(0x33ffd591)),
                        ),
                      ),
                      icon: const Icon(Icons.skip_next_rounded, size: 18),
                      label: Text(reunion ? resumeJourney : skipStory),
                    ),
                  ),
                const Spacer(),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 510),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedSwitcher(
                        duration: Duration(milliseconds: still ? 0 : 320),
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.bottomLeft,
                          children: [...previous, ?current],
                        ),
                        child: beat == StoryBeat.card
                            ? const SizedBox(key: ValueKey('title'))
                            : _Caption(
                                key: ValueKey(beat),
                                beat: beat,
                                label: label,
                                clock: clock,
                                length: length,
                                startedAt: beatAt,
                                still: still,
                                narrow: narrow,
                              ),
                      ),
                      if (reunion && clock.value == 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: FilledButton.icon(
                            onPressed: _finish,
                            style: FilledButton.styleFrom(
                              backgroundColor: _gold,
                              foregroundColor: _ink,
                            ),
                            icon: const Icon(Icons.flight_takeoff_rounded),
                            label: const Text(resumeJourney),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

const _ink = Color(0xff091822),
    _paper = Color(0xfffff4dd),
    _gold = Color(0xffffd591);

/// Reveals a beat: the place label, then the title, then the caption one
/// word at a time, in step with the film clock.
class _Caption extends StatelessWidget {
  const _Caption({
    super.key,
    required this.beat,
    required this.label,
    required this.clock,
    required this.length,
    required this.startedAt,
    required this.still,
    required this.narrow,
  });
  final StoryBeat beat;
  final String? label;
  final Animation<double> clock;
  final double length, startedAt;
  final bool still, narrow;

  @override
  Widget build(BuildContext context) {
    final words = beat.caption.split(' ');
    return Semantics(
      liveRegion: true,
      label: '${beat.title}। ${beat.caption}',
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: clock,
          builder: (context, _) {
            final local = still ? 99.0 : clock.value * length - startedAt;
            final head = _smooth(local / .45);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (label != null)
                  Opacity(
                    opacity: head,
                    child: Row(
                      children: [
                        Container(
                          width: 18 + 10 * head,
                          height: 1.5,
                          color: _gold,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            label!,
                            style: const TextStyle(
                              color: _gold,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                              letterSpacing: .3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 9),
                Transform.translate(
                  offset: Offset(0, 10 * (1 - _smooth((local - .08) / .5))),
                  child: Opacity(
                    opacity: _smooth((local - .08) / .5),
                    child: Text(
                      beat.title,
                      style: TextStyle(
                        fontFamily: 'Hind',
                        fontWeight: FontWeight.w600,
                        fontSize: narrow ? 29 : 34,
                        height: 1.2,
                        color: _paper,
                        shadows: const [
                          Shadow(color: Color(0x99000000), blurRadius: 12),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    children: [
                      for (var i = 0; i < words.length; i++)
                        TextSpan(
                          text: wordWithBreak(words, i),
                          style: TextStyle(
                            color: const Color(0xffe8ecea).withValues(
                              alpha: _smooth((local - .42 - i * .12) / .42),
                            ),
                          ),
                        ),
                    ],
                  ),
                  style: const TextStyle(
                    fontFamily: 'Hind',
                    fontSize: 17,
                    height: 1.5,
                    shadows: [Shadow(color: Color(0xaa000000), blurRadius: 8)],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Letterbox extends StatelessWidget {
  const _Letterbox({
    required this.clock,
    required this.length,
    required this.still,
  });
  final Animation<double> clock;
  final double length;
  final bool still;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (context, _) {
      final grow = still ? 1.0 : _smooth(clock.value * length / .9);
      final bar = MediaQuery.sizeOf(context).height * .055 * grow;
      return Column(
        children: [
          Container(height: bar, color: _ink),
          const Spacer(),
          Container(height: bar, color: _ink),
        ],
      );
    },
  );
}

/// The film's name, set like a title card, with the three calls as an
/// ornament: two dots together, then the late one.
class _TitleCard extends StatelessWidget {
  const _TitleCard({
    required this.clock,
    required this.length,
    required this.film,
    required this.still,
  });
  final Animation<double> clock;
  final double length;
  final StoryFilm film;
  final bool still;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (context, _) {
      final t = clock.value * length;
      final opening = film == StoryFilm.opening;
      if (opening ? t >= 2.6 : t < _endCard) return const SizedBox.shrink();
      final shown = still
          ? 1.0
          : opening
          ? _smooth((t - .3) / .7) * (1 - _smooth((t - 2.0) / .55))
          : _smooth((t - _endCard) / .9);
      final rise = 8 * (1 - shown);
      Widget dot([double size = 6]) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle),
      );
      Widget rule() => Container(
        width: 34,
        height: 1,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0x00ffd591), _gold, Color(0x00ffd591)],
          ),
        ),
      );
      return Align(
        alignment: Alignment(0, film == StoryFilm.opening ? -.5 : -.6),
        child: Opacity(
          opacity: shown,
          child: Transform.translate(
            offset: Offset(0, rise),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  colors: [Color(0x8c091822), Color(0x00091822)],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 30,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        dot(),
                        const SizedBox(width: 8),
                        dot(),
                        const SizedBox(width: 20),
                        dot(5),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        storyTitle,
                        style: const TextStyle(
                          fontFamily: 'Hind',
                          fontWeight: FontWeight.w600,
                          fontSize: 46,
                          height: 1.15,
                          color: _paper,
                          shadows: [
                            Shadow(color: Color(0xcc000000), blurRadius: 18),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        rule(),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            film == StoryFilm.opening
                                ? storySubtitle
                                : storyAnswer,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'Hind',
                              fontSize: 15.5,
                              color: _gold,
                              letterSpacing: .4,
                              shadows: [
                                Shadow(
                                  color: Color(0xcc000000),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        rule(),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
